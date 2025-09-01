class FetchYoutubeAnalyticsJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  WINDOW_DAYS = 28

  # Entry point – invoked by Sidekiq Scheduler daily at 3am
  # Can be called with either:
  # - perform_async(user_id) - processes all YouTube subscriptions for user
  # - perform_async(subscription_id) - processes specific subscription (new behavior)
  # - perform_async(subscription_id, options) - smart job manager integration
  def perform(id_param = nil, options = {})
    Rails.logger.info "[YouTubeJob] 🔄 FetchYouTubeAnalyticsJob started with param: #{id_param}"

    # Broadcast job started for specific users
    user_ids_to_notify = []
    
    begin
      # PRODUCTION FIX: Determine if the parameter is a user_id or subscription_id with validation
      if id_param.present?
        subscription = Subscription.find_by(id: id_param, platform: 'youtube', active: true)
        
        if subscription
          # PRODUCTION VALIDATION: Ensure subscription is still valid
          unless subscription.user&.present?
            Rails.logger.error "[YouTubeJob] ❌ Subscription #{id_param} has no valid user, skipping"
            return
          end
          
          # Called with subscription_id - process specific subscription
          Rails.logger.info "[YouTubeJob] 🎯 Processing specific subscription #{id_param}"
          user_ids_to_notify << subscription.user_id
          DataSyncChannel.broadcast_job_started(subscription.user_id, 'fetch_youtube_analytics')
          process_subscription(subscription, job_status_id)
        else
          # Called with user_id - process all user's YouTube subscriptions
          user = User.find_by(id: id_param)
          if user
            Rails.logger.info "[YouTubeJob] 👤 Processing all YouTube subscriptions for user #{id_param}"
            user_ids_to_notify << user.id
            DataSyncChannel.broadcast_job_started(user.id, 'fetch_youtube_analytics')
            process_user(user, job_status_id)
            # Detect spikes after metrics ensured
            begin
              YoutubeSpikeDetectorService.new(user).detect_spikes!
            rescue => e
              Rails.logger.error "[YouTubeJob] Spike detection failed for user ##{user.id}: #{e.message}"
            end
          else
            Rails.logger.error "[YouTubeJob] ❌ No user or subscription found with ID #{id_param}"
          end
        end
      else
        # Called without parameter - process all users with YouTube
        Rails.logger.info "[YouTubeJob] 🌍 Processing all users with YouTube subscriptions"
        users_with_youtube.find_each(batch_size: 100) do |user|
          user_ids_to_notify << user.id
          DataSyncChannel.broadcast_job_started(user.id, 'fetch_youtube_analytics')
          process_user(user, job_status_id)
          # Detect spikes after metrics ensured
          begin
            YoutubeSpikeDetectorService.new(user).detect_spikes!
          rescue => e
            Rails.logger.error "[YouTubeJob] Spike detection failed for user ##{user.id}: #{e.message}"
          end
        end
      end

      Rails.logger.info "[YouTubeJob] ✅ FetchYouTubeAnalyticsJob completed"
      
      # Broadcast completion to all users who were processed
      user_ids_to_notify.uniq.each do |user_id|
        DataSyncChannel.broadcast_analytics_job_completed(user_id, 'success')
        DataSyncChannel.broadcast_job_completed(user_id, 'fetch_youtube_analytics', 'success')
        DataSyncChannel.broadcast_data_ready(user_id, 'views', true)
        
        # Broadcast platform insights update for YouTube
        DataSyncChannel.broadcast_platform_insights_updated(user_id, 'youtube')
        
        # PRODUCTION FIX: Mark initial sync as completed for any subscriptions that needed it
        user = User.find_by(id: user_id)
        if user
          user.subscriptions.active.where(platform: 'youtube', initial_sync_needed: true).find_each do |subscription|
            begin
              subscription.mark_initial_sync_completed!
              Rails.logger.info "[InitialSync] ✅ Marked subscription #{subscription.id} (#{subscription.display_name}) as initial sync completed"
              
              # Clear any stale cache for this user to ensure fresh data
              Rails.cache.delete_matched("dashboard_kpis_#{user_id}*")
              Rails.cache.delete_matched("youtube_metrics_#{user_id}*")
              
            rescue => sync_error
              Rails.logger.error "[InitialSync] ❌ Failed to mark sync complete for subscription #{subscription.id}: #{sync_error.message}"
              # Don't let this stop the overall job success
            end
          end
        end
        
        Rails.logger.info "[YouTubeJob] 📡 Broadcasted analytics completion to user #{user_id}"
      end
      
      # *** SMART JOB MANAGER INTEGRATION ***
      # Chain next job if this was called by SmartJobManager
      if options.is_a?(Hash) && options['chain_next'] && options['user_id']
        Rails.logger.info "[YouTubeJob] 🔗 Smart job chaining: triggering next job in sequence"
        SmartYoutubeJobManager.chain_next_job(
          self.class.name,
          id_param,
          options['user_id'],
          options
        )
      end
      
    rescue => e
      Rails.logger.error "[YouTubeJob] ❌ Fatal error in FetchYouTubeAnalyticsJob: #{e.message}"
      Rails.logger.error "[YouTubeJob] 🔍 Backtrace: #{e.backtrace.first(5).join('\n')}"
      
      # Broadcast failure to all users who were being processed
      user_ids_to_notify.uniq.each do |user_id|
        DataSyncChannel.broadcast_job_failed(user_id, 'fetch_youtube_analytics', e.message)
        Rails.logger.info "[YouTubeJob] 📡 Broadcasted analytics failure to user #{user_id}"
      end
      
      raise e # Re-raise for Sidekiq retry handling
    end
  end

  private

  # Active YouTube users (at least one active subscription)
  def users_with_youtube
    User.joins(:subscriptions)
        .merge(Subscription.active.where(platform: 'youtube'))
        .distinct
  end

  def process_user(user, job_status_id = nil)
    Rails.logger.info "[YouTubeJob] ▶️  User ##{user.id} (#{user.email})"

    # Find job status record if provided
    job_status = job_status_id ? YoutubeAnalyticsRefreshJob.find_by(id: job_status_id, user: user) : nil

    # Process ALL YouTube subscriptions for this user
    subscriptions = user.subscriptions.active.where(platform: 'youtube')
    unless subscriptions.any?
      Rails.logger.warn "[YouTubeJob] Skipping user ##{user.id} – no active YouTube subscriptions"
      job_status&.mark_failed("No active YouTube subscriptions found")
      return
    end

    Rails.logger.info "[YouTubeJob] 📺 Processing #{subscriptions.count} YouTube subscriptions for user ##{user.id}"
    
    subscriptions.each do |subscription|
      Rails.logger.info "[YouTubeJob] 🔄 Processing subscription #{subscription.id} (#{subscription.account_name})"
      process_subscription(subscription, job_status_id)
    end
  end

  def process_subscription(subscription, job_status_id = nil)
    Rails.logger.info "[YouTubeJob] 🎯 Processing subscription ##{subscription.id} (#{subscription.account_name})"

    # Find job status record if provided
    job_status = job_status_id ? YoutubeAnalyticsRefreshJob.find_by(id: job_status_id, user: subscription.user) : nil

    # Force refresh: fetch last 28 days of data regardless of existing status
    Rails.logger.info "[YouTubeJob] 🔄 Force refreshing last 28 days for subscription ##{subscription.id}"
    
    end_date = Date.yesterday
    start_date = end_date - 27.days
    
    service = YoutubeService.new(subscription)
    if service.analytics_api_available?
      begin
        # Force fetch fresh data for the last 28 days
        service.fetch_and_store_analytics_data(start_date, end_date)
        Rails.logger.info "[YouTubeJob] ✅ Successfully refreshed data for subscription ##{subscription.id}"
        
        # === NEW: Fetch and store comprehensive analytics data ===
        Rails.logger.info "[YouTubeJob] 🚀 Fetching comprehensive analytics data for subscription ##{subscription.id}"
        comprehensive_data = service.get_analytics_data(start_date, end_date)
        store_comprehensive_analytics_data(subscription, comprehensive_data, start_date, end_date)
        Rails.logger.info "[YouTubeJob] ✅ Stored comprehensive analytics data for subscription ##{subscription.id}"

        # === NEW: Create YoutubeDailyMetric records from stored analytics data ===
        Rails.logger.info "[YouTubeJob] 📊 Creating YoutubeDailyMetric records for subscription ##{subscription.id}"
        
        # Read from stored youtube_analytics_data and convert to YoutubeDailyMetric
        analytics_data = subscription.youtube_analytics_data.where(date: start_date..end_date)
        Rails.logger.info "[YouTubeJob] 📊 Found #{analytics_data.count} analytics records to process"
        
        if analytics_data.any?
          analytics_data.each do |row|
            safe_upsert_daily_metric(
              user_id: subscription.user.id,
              subscription_id: subscription.id,
              analytics_date: row.date,
              views: row.views || 0,
              watch_time_hours: (row.estimated_minutes_watched || 0).to_f / 60.0,
              subscribers: row.net_subscribers || 0,
              revenue: (row.estimated_revenue || 0).to_f,
              api_status: YoutubeDailyMetric.api_statuses[:success],
              error_message: nil
            )
            
            Rails.logger.info "[YouTubeJob] 📈 Created daily metric for #{row.date}: #{row.views} views"
          end
        else
          # No analytics data available - create zero metrics for the date range
          Rails.logger.warn "[YouTubeJob] ⚠️ No analytics data available, creating zero metrics for new channel"
          (start_date..end_date).each do |date|
            safe_upsert_daily_metric(
              user_id: subscription.user.id,
              subscription_id: subscription.id,
              analytics_date: date,
              views: 0,
              watch_time_hours: 0.0,
              subscribers: 0,
              revenue: 0.0,
              api_status: YoutubeDailyMetric.api_statuses[:missing],
              error_message: "No analytics data available for new channel"
            )
          end
        end
        
        Rails.logger.info "[YouTubeJob] ✅ Created YoutubeDailyMetric records for subscription ##{subscription.id}"
        # === END NEW ===

        # Check if new data was actually fetched
        new_metrics = YoutubeDailyMetric.where(subscription: subscription, analytics_date: start_date..end_date)
        if new_metrics.any?
          success_count = new_metrics.where(api_status: 'success').count
          missing_count = new_metrics.where(api_status: 'missing').count
          if success_count > 0
            job_status&.mark_success("Successfully refreshed #{success_count} days of data")
          else
            job_status&.mark_success("Created #{missing_count} placeholder records for new channel")
          end
        else
          job_status&.mark_no_new_data("No data could be created")
        end
      rescue => e
        Rails.logger.error "[YouTubeJob] ❌ Failed to refresh data for subscription ##{subscription.id}: #{e.message}"
        job_status&.mark_failed("Failed to refresh data: #{e.message}")
        log_error(subscription.user, e, 'force_refresh')
      end
    else
      Rails.logger.warn "[YouTubeJob] ⚠️ Analytics API not available for subscription ##{subscription.id}"
      job_status&.mark_failed("Analytics API not available")
    end

    # Update subscription sync timestamp
    subscription.update!(last_synced_at: Time.current)

  rescue => e
    job_status&.mark_failed("Job failed: #{e.message}")
    log_error(subscription.user, e, 'process_subscription')
  end



  # Fetch views and related metrics for a specific date using YoutubeService.
  def fetch_views_for_date(subscription, date)
    service = YoutubeService.new(subscription)
    return nil unless service.analytics_api_available?

    # YouTube Analytics API requires a date range; request single day range
    data = service.get_analytics_data(date, date)

    if data && data[:views_data]&.any?
      
      views_row = data[:views_data].first
      subs_row = data[:subscriber_data]&.first
      revenue_row = data[:revenue_data]&.first
      watch_time_row = data[:watch_time_data]&.first if data[:watch_time_data]

      {
        views: views_row[:views],
        watch_time_minutes: watch_time_row ? watch_time_row[:watch_time_minutes] : nil,
        subscribers: subs_row ? subs_row[:net_subscribers] : nil,
        revenue_cents: revenue_row ? (revenue_row[:estimated_revenue] * 100).to_i : nil
      }
    else
      nil
    end
  rescue => e
    Rails.logger.warn "[YouTubeJob] fetch_views_for_date failed for sub ##{subscription.id} #{date}: #{e.message}"
    nil
  end

  # Store metric row ensuring idempotency via upsert
  def store_youtube_metric(user, subscription, date, metric_hash, status = 'valid')
    YoutubeDailyMetric.safe_upsert({
      user_id: user.id,
      subscription_id: subscription.id,
      analytics_date: date,
      views: metric_hash[:views],
      watch_time_hours: metric_hash[:watch_time_minutes].to_f / 60.0,
      subscribers: metric_hash[:subscribers],
      revenue: metric_hash[:revenue_cents].to_f / 100.0,
      api_status: status,
      error_message: nil,
      created_at: Time.current,
      updated_at: Time.current
    })
  rescue => e
    Rails.logger.error "[YouTubeJob] Failed to store metric for user ##{user.id} date #{date}: #{e.message}"
    log_error(user, e, 'store_youtube_metric')
  end

  # Centralised error logging
  def log_error(user, exception, context)
    Rails.logger.error "[YouTubeJob] ❌ #{context} failure for user ##{user.id}: #{exception.message}"
    YoutubeApiLog.create!(
      user: user,
      operation: "FetchYouTubeAnalyticsJob:#{context}",
      analytics_date: nil,
      error_message: exception.message,
      metadata: { backtrace: exception.backtrace.take(5) }
    ) rescue nil
  end

  # Safe upsert method to prevent PG::UniqueViolation errors
  def safe_upsert_daily_metric(attributes)
    begin
      # Try Rails upsert first
      YoutubeDailyMetric.upsert(
        attributes.merge(
          created_at: Time.current,
          updated_at: Time.current
        ),
        unique_by: [:subscription_id, :analytics_date]
      )
    rescue NoMethodError, ActiveRecord::RecordNotUnique, PG::UniqueViolation => e
      Rails.logger.warn "[YouTubeJob] Upsert failed, using find_or_initialize_by: #{e.message}"
      
      # Fallback: find existing record and update it
      metric = YoutubeDailyMetric.find_or_initialize_by(
        subscription_id: attributes[:subscription_id],
        analytics_date: attributes[:analytics_date]
      )
      
      metric.assign_attributes(attributes.except(:subscription_id, :analytics_date))
      metric.updated_at = Time.current
      metric.save!
      
      Rails.logger.info "[YouTubeJob] Successfully saved metric via fallback method"
    end
  end
  
  # Store comprehensive analytics data in the new table
  def store_comprehensive_analytics_data(subscription, comprehensive_data, start_date, end_date)
    return unless comprehensive_data && subscription
    
    Rails.logger.info "[YouTubeJob] 🔄 Processing comprehensive analytics for #{(start_date..end_date).count} days"
    
    # Process daily data if available
    if comprehensive_data[:views_data]&.any?
      # Group all data by date for efficient storage
      daily_data = {}
      
      # Process views data
      comprehensive_data[:views_data].each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:views] = row[:views] || row['views'] || 0
      end
      
      # Process watch time data
      comprehensive_data[:watch_time_data]&.each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:estimated_minutes_watched] = row[:estimatedMinutesWatched] || row['estimatedMinutesWatched'] || 0
        daily_data[date][:average_view_duration] = row[:averageViewDuration] || row['averageViewDuration'] || 0
        daily_data[date][:average_view_percentage] = row[:averageViewPercentage] || row['averageViewPercentage'] || 0
      end
      
      # Process engagement data
      comprehensive_data[:engagement_data]&.each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:likes] = row[:likes] || row['likes'] || 0
        daily_data[date][:dislikes] = row[:dislikes] || row['dislikes'] || 0
        daily_data[date][:shares] = row[:shares] || row['shares'] || 0
        daily_data[date][:comments] = row[:comments] || row['comments'] || 0
      end
      
      # Process subscriber data
      comprehensive_data[:subscriber_data]&.each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:subscribers_gained] = row[:subscribersGained] || row['subscribersGained'] || 0
        daily_data[date][:subscribers_lost] = row[:subscribersLost] || row['subscribersLost'] || 0
      end
      
      # Process interaction data
      comprehensive_data[:interaction_data]&.each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:playlist_adds] = row[:playlistAdds] || row['playlistAdds'] || 0
        daily_data[date][:playlist_removes] = row[:playlistRemoves] || row['playlistRemoves'] || 0
      end
      
      # Process annotation data
      comprehensive_data[:annotation_data]&.each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:annotation_ctr] = row[:annotationClickThroughRate] || row['annotationClickThroughRate'] || 0
        daily_data[date][:annotation_close_rate] = row[:annotationCloseRate] || row['annotationCloseRate'] || 0
      end
      
      # Process revenue data
      comprehensive_data[:revenue_data]&.each do |row|
        date = row[:date] || row['date']
        next unless date
        
        daily_data[date] ||= { date: date }
        daily_data[date][:estimated_revenue] = row[:estimatedRevenue] || row['estimatedRevenue'] || 0
      end
      
      # Store aggregated dimensional data as JSON
      aggregated_data = {
        traffic_sources: comprehensive_data[:traffic_sources] || [],
        demographics: comprehensive_data[:demographics] || {},
        geography: comprehensive_data[:geography_data] || [],
        device_breakdown: comprehensive_data[:device_data] || [],
        search_terms: comprehensive_data[:search_terms] || []
      }
      
      # Save each day's comprehensive data
      daily_data.each do |date, data|
        begin
          YoutubeComprehensiveAnalytic.create!(
            user: subscription.user,
            subscription: subscription,
            date: Date.parse(date.to_s),
            views: data[:views] || 0,
            estimated_minutes_watched: data[:estimated_minutes_watched],
            average_view_duration: data[:average_view_duration],
            average_view_percentage: data[:average_view_percentage],
            subscribers_gained: data[:subscribers_gained] || 0,
            subscribers_lost: data[:subscribers_lost] || 0,
            likes: data[:likes] || 0,
            dislikes: data[:dislikes] || 0,
            shares: data[:shares] || 0,
            comments: data[:comments] || 0,
            playlist_adds: data[:playlist_adds] || 0,
            playlist_removes: data[:playlist_removes] || 0,
            annotation_ctr: data[:annotation_ctr],
            annotation_close_rate: data[:annotation_close_rate],
            estimated_revenue: data[:estimated_revenue],
            traffic_sources: aggregated_data[:traffic_sources],
            demographics: aggregated_data[:demographics],
            geography: aggregated_data[:geography],
            device_breakdown: aggregated_data[:device_breakdown],
            search_terms: aggregated_data[:search_terms]
          )
          
          Rails.logger.info "[YouTubeJob] 💾 Stored comprehensive analytics for #{date}"
        rescue ActiveRecord::RecordNotUnique => e
          Rails.logger.info "[YouTubeJob] 🔄 Updating existing comprehensive analytics for #{date}"
          # Update existing record
          existing = YoutubeComprehensiveAnalytic.find_by(
            user: subscription.user,
            subscription: subscription,
            date: Date.parse(date.to_s)
          )
          
          if existing
            existing.update!(
              views: data[:views] || 0,
              estimated_minutes_watched: data[:estimated_minutes_watched],
              average_view_duration: data[:average_view_duration],
              average_view_percentage: data[:average_view_percentage],
              subscribers_gained: data[:subscribers_gained] || 0,
              subscribers_lost: data[:subscribers_lost] || 0,
              likes: data[:likes] || 0,
              dislikes: data[:dislikes] || 0,
              shares: data[:shares] || 0,
              comments: data[:comments] || 0,
              playlist_adds: data[:playlist_adds] || 0,
              playlist_removes: data[:playlist_removes] || 0,
              annotation_ctr: data[:annotation_ctr],
              annotation_close_rate: data[:annotation_close_rate],
              estimated_revenue: data[:estimated_revenue],
              traffic_sources: aggregated_data[:traffic_sources],
              demographics: aggregated_data[:demographics],
              geography: aggregated_data[:geography],
              device_breakdown: aggregated_data[:device_breakdown],
              search_terms: aggregated_data[:search_terms]
            )
            Rails.logger.info "[YouTubeJob] ✅ Updated comprehensive analytics for #{date}"
          end
        rescue => e
          Rails.logger.error "[YouTubeJob] ❌ Failed to store comprehensive analytics for #{date}: #{e.message}"
        end
      end
      
      Rails.logger.info "[YouTubeJob] 🎉 Comprehensive analytics storage completed for #{daily_data.keys.count} days"
    else
      Rails.logger.warn "[YouTubeJob] ⚠️ No comprehensive analytics data available to store"
    end
  rescue => e
    Rails.logger.error "[YouTubeJob] ❌ Error storing comprehensive analytics: #{e.message}"
    Rails.logger.error "[YouTubeJob] 🔍 Backtrace: #{e.backtrace.first(5).join('\n')}"
  end
end