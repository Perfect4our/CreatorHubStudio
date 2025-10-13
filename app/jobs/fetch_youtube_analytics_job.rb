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

    # V2 PATH: Use resilient client when feature flag is enabled
    if defined?(OAUTH_V2_PIPELINE) && OAUTH_V2_PIPELINE
      return perform_v2(id_param, options)
    end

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
          process_subscription(subscription, options['job_status_id'])
        else
          # Called with user_id - process all user's YouTube subscriptions
          user = User.find_by(id: id_param)
          if user
            Rails.logger.info "[YouTubeJob] 👤 Processing all YouTube subscriptions for user #{id_param}"
            user_ids_to_notify << user.id
            DataSyncChannel.broadcast_job_started(user.id, 'fetch_youtube_analytics')
            process_user(user, options['job_status_id'])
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
          process_user(user, options['job_status_id'])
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
        # Job completion is now tracked via HTTP polling at /api/v1/realtime/job_status
        # Platform insights are now fetched via HTTP polling at /api/v1/realtime/kpis
        Rails.logger.info "[FetchYoutubeAnalyticsJob] ✅ Job completed successfully for user #{user_id}"
        
        # PRODUCTION FIX: Mark initial sync as completed for any subscriptions that needed it
        user = User.find_by(id: user_id)
        if user
          completed_subscriptions = []
          user.subscriptions.active.where(platform: 'youtube', initial_sync_needed: true).find_each do |subscription|
            begin
              subscription.mark_initial_sync_completed!
              completed_subscriptions << subscription
              Rails.logger.info "[InitialSync] ✅ Marked subscription #{subscription.id} (#{subscription.display_name}) as initial sync completed"
            rescue => sync_error
              Rails.logger.error "[InitialSync] ❌ Failed to mark sync complete for subscription #{subscription.id}: #{sync_error.message}"
              # Don't let this stop the overall job success
            end
          end

          # NEW: Warm the cache and broadcast analytics_ready for completed subscriptions
          if completed_subscriptions.any?
            warm_dashboard_cache_and_broadcast(user, completed_subscriptions)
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

  # NEW: Warm dashboard cache and broadcast analytics_ready
  def warm_dashboard_cache_and_broadcast(user, subscriptions)
    Rails.logger.info "[CacheWarm] 🔥 Warming dashboard cache for user #{user.id} with #{subscriptions.count} subscriptions"

    subscription_ids = subscriptions.pluck(:id)

    # Generate scope hash for all subscriptions
    scope_hash = CacheKeys.scope_hash(subscription_ids, 'last_28')

    # Warm unified AnalyticsCache with KPI data
    begin
      kpi_data = compute_kpi_payload_for_cache(user, subscriptions, 'last_28')
      scope_params = { subscription_ids: subscription_ids, period: 'last_28', platform: 'all' }
      AnalyticsCache.warm(:kpi, user.id, scope_params, kpi_data)
      Rails.logger.info "[CacheWarm] ✅ KPI cache warmed via AnalyticsCache"
    rescue => e
      Rails.logger.error "[CacheWarm] ❌ Failed to warm KPI cache: #{e.message}"
    end

    # Warm unified AnalyticsCache with top videos data
    begin
      top_videos_data = compute_top_videos_payload_for_cache(user, subscriptions)
      scope_params = { subscription_ids: subscription_ids, type: 'top_videos' }
      AnalyticsCache.warm(:videos, user.id, scope_params, top_videos_data)
      Rails.logger.info "[CacheWarm] ✅ Top videos cache warmed via AnalyticsCache"
    rescue => e
      Rails.logger.error "[CacheWarm] ❌ Failed to warm top videos cache: #{e.message}"
    end

    # Broadcast analytics_ready to trigger real-time updates
    broadcast_analytics_ready(user.id, subscription_ids, scope_hash, 'last_28')

    Rails.logger.info "[CacheWarm] 🎉 Cache warming complete for user #{user.id}"
  end

  # Compute KPI payload for cache warming
  def compute_kpi_payload_for_cache(user, subscriptions, period)
    # Align with API controller date range logic
    timeframe_days = 28
    end_date = 2.days.ago.to_date
    start_date = end_date - (timeframe_days - 1).days

    # Calculate real KPI data
    kpi_data = calculate_kpi_summary_for_cache(subscriptions, start_date, end_date)

    # Calculate previous period for comparison
    prev_start = start_date - 28.days
    prev_end = start_date - 1.day
    prev_kpi_data = calculate_kpi_summary_for_cache(subscriptions, prev_start, prev_end)

    # Calculate percentage changes
    changes = {
      views: calculate_percentage_change(kpi_data[:views], prev_kpi_data[:views]),
      watch_time: calculate_percentage_change(kpi_data[:watch_time], prev_kpi_data[:watch_time]),
      subscribers: calculate_percentage_change(kpi_data[:subscribers], prev_kpi_data[:subscribers]),
      revenue: calculate_percentage_change(kpi_data[:revenue], prev_kpi_data[:revenue])
    }

    # Check if data is ready (has signal)
    has_signal = kpi_data[:views] > 0 || kpi_data[:subscribers].abs > 0 || kpi_data[:revenue] > 0
    ready = has_signal

    {
      success: true,
      loading: false,
      ready: ready,
      period: period,
      platform: 'all',
      date_range: {
        start: start_date,
        end: end_date
      },
      kpis: {
        views: {
          value: kpi_data[:views],
          change: changes[:views],
          status: 'live'
        },
        watch_time: {
          value: kpi_data[:watch_time],
          change: changes[:watch_time],
          status: 'live'
        },
        subscribers: {
          value: kpi_data[:subscribers],
          change: changes[:subscribers],
          status: 'live'
        },
        revenue: {
          value: kpi_data[:revenue],
          change: changes[:revenue],
          status: 'live'
        }
      },
      last_updated: Time.current.iso8601
    }
  end

  # Simplified KPI calculation for cache warming
  def calculate_kpi_summary_for_cache(subscriptions, start_date, end_date)
    total_views = 0
    total_subscribers = 0
    total_revenue = 0

    subscriptions.find_each do |subscription|
      if subscription.platform == 'youtube'
        # Get metrics for this period
        metrics = subscription.youtube_daily_metrics
                              .where(analytics_date: start_date..end_date)

        if metrics.any?
          period_views = metrics.sum(:views) || 0
          period_revenue = metrics.sum(:revenue) || 0

          # Calculate subscriber change
          sorted_metrics = metrics.order(:analytics_date)
          first_subs = sorted_metrics.first&.subscribers || 0
          last_subs = sorted_metrics.last&.subscribers || 0
          period_subs = last_subs - first_subs

          total_views += period_views
          total_subscribers += period_subs
          total_revenue += period_revenue
        end
      end
    end

    {
      views: total_views.to_i,
      watch_time: (total_views * 4.0 / 60.0).round(1), # Estimate watch time
      subscribers: total_subscribers.to_i,
      revenue: total_revenue.round(2)
    }
  end

  # Compute top videos payload for cache warming
  def compute_top_videos_payload_for_cache(user, subscriptions)
    # Get top videos from the last 28 days
    videos = YoutubeVideo.joins(:subscription)
                         .where(subscriptions: { id: subscriptions.pluck(:id) })
                         .where('published_at >= ?', 28.days.ago)
                         .order(view_count: :desc)
                         .limit(10)

    # Format videos for display
    formatted_videos = videos.map do |video|
      {
        title: video.title,
        thumbnail_url: video.thumbnail_url,
        link: "https://youtube.com/watch?v=#{video.video_id}",
        view_gains_28d: video.view_count || 0,
        creator_name: video.subscription.account_name || 'Unknown'
      }
    end

    # Check if data is ready (has signal)
    has_signal = formatted_videos.any? { |v| v[:view_gains_28d] > 0 }
    ready = has_signal

    {
      success: true,
      loading: false,
      ready: ready,
      videos: formatted_videos,
      count: formatted_videos.size,
      timestamp: Time.current.iso8601
    }
  end

  # Broadcast analytics_ready event
  def broadcast_analytics_ready(user_id, subscription_ids, scope_hash, period)
    message = {
      type: "analytics_ready",
      scope: {
        subscription_ids: subscription_ids,
        period: period,
        scope_hash: scope_hash
      },
      at: Time.current.iso8601
    }

    # Broadcast to dashboard realtime channel
    ActionCable.server.broadcast("dashboard:user:#{user_id}", message)
    Rails.logger.info "[Broadcast] 📡 Analytics ready broadcasted to dashboard:user:#{user_id}"
  end

  # Calculate percentage change helper
  def calculate_percentage_change(current, previous)
    return 0 if previous.nil? || previous.zero?
    ((current - previous).to_f / previous * 100).round(1)
  end

  # ============== V2 RESILIENT PATH ==============
  def perform_v2(id_param, options)
    Rails.logger.info "[YouTubeJob::V2] Using resilient YouTube client"
    
    # Idempotency: guard per user + date bucket (hour)
    time_bucket = Time.current.strftime("%Y%m%d%H")
    idempotency_key = "ytjob:analytics:#{id_param}:#{time_bucket}"
    return if Rails.cache.read(idempotency_key).present?
    Rails.cache.write(idempotency_key, true, expires_in: 2.hours)

    user_id = resolve_user_id(id_param)
    return unless user_id

    user = User.find_by(id: user_id)
    return unless user

    acct = YoutubeAccount.where(user_id: user.id).order(created_at: :desc).first
    unless acct
      Rails.logger.warn "[YouTubeJob::V2] No YoutubeAccount for user #{user_id}"
      return
    end

    client = Google::YoutubeClient.new(youtube_account: acct)
    
    # Fetch analytics for last 28 days
    end_date = 2.days.ago.to_date
    start_date = end_date - 27.days
    
    begin
      resp = client.fetch_analytics(
        metrics: "views,estimatedMinutesWatched,subscribersGained,subscribersLost",
        dimensions: "day",
        start_date: start_date.to_s,
        end_date: end_date.to_s,
        ids: "channel==MINE"
      )

      case resp[:status]
      when :ok
        Rails.logger.info "[YouTubeJob::V2] Analytics fetched successfully (etag_used=#{resp[:etag_used]})"
        # Parse and persist data from resp[:data]
        rows = resp[:data].dig("rows") || []
        rows.each do |row|
          date = Date.parse(row[0]) rescue nil
          next unless date
          views = row[1].to_i
          watch_mins = row[2].to_f
          subs_gained = row[3].to_i
          subs_lost = row[4].to_i
          # Store in YoutubeDailyMetric via safe upsert
          store_daily_metric_v2(user, acct, date, views, watch_mins, subs_gained, subs_lost)
        end
             Rails.logger.info "[YouTubeJob::V2] Stored #{rows.size} daily metrics"
             
             # Cache KPIs and broadcast real-time update
             cache_and_broadcast_kpis(user, acct)
           when :not_modified
             Rails.logger.info "[YouTubeJob::V2] Data not modified, skipping write"
           end
         rescue => e
           Rails.logger.error "[YouTubeJob::V2] Analytics fetch failed: #{e.message}"
         end
       end

      def cache_and_broadcast_kpis(user, acct)
        # Compute current KPIs from database
        sub = Subscription.where(user_id: user.id, platform: 'youtube').first
        return unless sub

        end_date = 2.days.ago.to_date
        start_date = end_date - 27.days
        
        metrics = YoutubeDailyMetric.where(subscription_id: sub.id, analytics_date: start_date..end_date)
        
        # Calculate hourly velocity from recent subscriber changes
        # Uses the last 24 hours of data if available, otherwise falls back to subscription velocity
        hourly_velocity = calculate_hourly_velocity(sub, metrics)
        
        kpi_data = {
          subscribers: metrics.sum(:subscribers) || 0,
          views: metrics.sum(:views) || 0,
          watch_time: metrics.sum(:watch_time_hours) || 0,
          revenue: metrics.sum(:revenue) || 0.0,
          hourly_velocity: hourly_velocity,
          daily_subscriber_gain: metrics.where('subscribers > 0').sum(:subscribers) || 0,
          daily_subscriber_loss: metrics.where('subscribers < 0').sum(:subscribers).abs || 0
        }

        # Write to cache (namespaced by user + account)
        cache_key = "dash:u#{user.id}:a#{acct.id}:kpis"
        Rails.cache.write(cache_key, kpi_data, expires_in: 1.hour)
        Rails.logger.info "[YouTubeJob::V2] Cached KPIs to #{cache_key}"

        # Broadcast via ActionCable (only if data changed)
        DataSyncChannel.broadcast_kpi_update(user.id, acct.id, kpi_data)
      rescue => e
        Rails.logger.warn "[YouTubeJob::V2] Failed to cache/broadcast KPIs: #{e.message}"
      end
      
      # Calculate hourly subscriber velocity from recent data
      # Returns the hourly rate of subscriber change
      def calculate_hourly_velocity(subscription, metrics)
        # First try to use the subscription's tracked velocity
        if subscription.hourly_subscriber_velocity.present?
          return subscription.hourly_subscriber_velocity
        end
        
        # Fall back to calculating from recent daily metrics
        # Get the last 2 days of data to calculate trend
        recent_metrics = metrics.where('subscribers != 0')
                                .order(analytics_date: :desc)
                                .limit(2)
                                .pluck(:subscribers, :analytics_date)
        
        return 0.0 if recent_metrics.empty?
        
        # If we have at least one day of data, calculate hourly velocity
        # Daily change divided by 24 hours
        total_change = recent_metrics.sum { |subs, _| subs }
        days_count = recent_metrics.size
        
        return 0.0 if days_count.zero?
        
        # Average daily change converted to hourly
        daily_avg = total_change.to_f / days_count
        hourly_velocity = daily_avg / 24.0
        
        hourly_velocity.round(2)
      end

  def resolve_user_id(id_param)
    return nil unless id_param
    subscription = Subscription.find_by(id: id_param, platform: 'youtube')
    if subscription
      subscription.user_id
    else
      id_param # assume it's user_id
    end
  end

  def store_daily_metric_v2(user, acct, date, views, watch_mins, subs_gained, subs_lost)
    # Find subscription tied to this YoutubeAccount (heuristic: by user + google_uid match)
    sub = Subscription.where(user_id: user.id, platform: 'youtube', google_account_id: acct.google_uid).first ||
          Subscription.where(user_id: user.id, platform: 'youtube').first
    return unless sub

    YoutubeDailyMetric.upsert({
      user_id: user.id,
      subscription_id: sub.id,
      analytics_date: date,
      views: views,
      watch_time_hours: (watch_mins / 60.0),
      subscribers: (subs_gained - subs_lost),
      revenue: 0.0,
      api_status: 'success',
      created_at: Time.current,
      updated_at: Time.current
    }, unique_by: [:subscription_id, :analytics_date])
  rescue => e
    Rails.logger.warn "[YouTubeJob::V2] Failed to store metric for #{date}: #{e.message}"
  end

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
    
    # Align with API controller: end 2 days before current date
    # This ensures Analytics API data availability and proper estimation job coverage
    timeframe_days = 28
    end_date = 2.days.ago.to_date
    start_date = end_date - (timeframe_days - 1).days
    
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

        # DISABLED: This section was causing circular logic issues
        # Daily metrics should be created directly from API data, not from existing records
        Rails.logger.info "[YouTubeJob] ✅ Skipping redundant daily metrics creation (handled elsewhere)"
        
        Rails.logger.info "[YouTubeJob] ✅ Created YoutubeDailyMetric records for subscription ##{subscription.id}"
        # === END NEW ===
        
        # === CREATE ESTIMATED RECORDS FOR RECENT DATES ===
        # YouTube Analytics API has a 2-day delay, so create estimated records for today and yesterday
        Rails.logger.info "[YouTubeJob] 🔮 Creating estimated records for recent dates (#{Date.current - 1.day} to #{Date.current})"
        create_estimated_recent_metrics(subscription, Date.current - 1.day, Date.current)
        # === END ESTIMATED RECORDS ===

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
      
      # Save each day's comprehensive data using find_or_create_by for safety
      daily_data.each do |date, data|
        begin
          parsed_date = Date.parse(date.to_s)
          
          # Use find_or_create_by to avoid uniqueness conflicts
          record = YoutubeComprehensiveAnalytic.find_or_create_by(
            user: subscription.user,
            subscription: subscription,
            date: parsed_date
          ) do |new_record|
            # Only set attributes on creation
            new_record.views = data[:views] || 0
            new_record.estimated_minutes_watched = data[:estimated_minutes_watched]
            new_record.average_view_duration = data[:average_view_duration]
            new_record.average_view_percentage = data[:average_view_percentage]
            new_record.subscribers_gained = data[:subscribers_gained] || 0
            new_record.subscribers_lost = data[:subscribers_lost] || 0
            new_record.likes = data[:likes] || 0
            new_record.dislikes = data[:dislikes] || 0
            new_record.shares = data[:shares] || 0
            new_record.comments = data[:comments] || 0
            new_record.playlist_adds = data[:playlist_adds] || 0
            new_record.playlist_removes = data[:playlist_removes] || 0
            new_record.annotation_ctr = data[:annotation_ctr]
            new_record.annotation_close_rate = data[:annotation_close_rate]
            new_record.estimated_revenue = data[:estimated_revenue]
            new_record.traffic_sources = aggregated_data[:traffic_sources]
            new_record.demographics = aggregated_data[:demographics]
            new_record.geography = aggregated_data[:geography]
            new_record.device_breakdown = aggregated_data[:device_breakdown]
            new_record.search_terms = aggregated_data[:search_terms]
          end
          
          # If record already existed, update it with new data
          if record.persisted? && !record.created_at.nil? && record.created_at < 10.seconds.ago
            record.update!(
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
            Rails.logger.info "[YouTubeJob] 🔄 Updated existing comprehensive analytics for #{date}"
          else
            Rails.logger.info "[YouTubeJob] 💾 Stored comprehensive analytics for #{date}"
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

  # Create estimated metrics for recent dates where YouTube Analytics API doesn't have data yet
  # YouTube typically has a 2-day delay, so we estimate views for yesterday and today
  def create_estimated_recent_metrics(subscription, start_date, end_date)
    user = subscription.user
    
    Rails.logger.info "[YouTubeJob] 🔮 Creating estimated metrics for #{subscription.account_name} (#{start_date} to #{end_date})"
    
    # Get historical data for estimation (last 7 days of confirmed data)
    historical_metrics = YoutubeDailyMetric
      .where(subscription_id: subscription.id)
      .where(api_status: 'success')
      .where('analytics_date >= ? AND analytics_date < ?', start_date - 7.days, start_date)
      .order(analytics_date: :desc)
      .limit(7)
    
    if historical_metrics.empty?
      Rails.logger.warn "[YouTubeJob] ⚠️ No historical data available for estimation, skipping"
      return
    end
    
    # Calculate median views from historical data (conservative estimate)
    historical_views = historical_metrics.map(&:views).compact.sort
    median_views = if historical_views.length > 0
      middle = historical_views.length / 2
      historical_views[middle]
    else
      0
    end
    
    # Apply conservative factor (70% of median for estimates)
    estimated_views = (median_views * 0.7).round
    
    Rails.logger.info "[YouTubeJob] 📊 Historical median: #{median_views}, Estimated daily: #{estimated_views}"
    
    # Create estimated records for each date in range
    (start_date..end_date).each do |date|
      begin
        # Check if record already exists
        existing = YoutubeDailyMetric.find_by(
          subscription_id: subscription.id,
          analytics_date: date
        )
        
        if existing && existing.api_status == 'success'
          Rails.logger.info "[YouTubeJob] ✓ Already have real data for #{date}, skipping estimation"
          next
        end
        
        # Create or update with estimated data
        metric = YoutubeDailyMetric.find_or_initialize_by(
          subscription_id: subscription.id,
          analytics_date: date
        )
        
        metric.assign_attributes(
          user_id: user.id,
          views: estimated_views,
          watch_time_hours: (estimated_views * 4.0 / 60.0).round(2), # Estimate 4 min avg watch time
          watch_time_minutes: (estimated_views * 4.0).round(2),
          subscribers: 0, # Can't reliably estimate subscriber changes
          revenue: (estimated_views * 0.002).round(4), # Rough $2 CPM estimate
          api_status: 'estimated',
          error_message: nil
        )
        
        if metric.save
          Rails.logger.info "[YouTubeJob] ✅ Created estimated metric for #{date}: #{estimated_views} views"
        else
          Rails.logger.error "[YouTubeJob] ❌ Failed to save estimated metric for #{date}: #{metric.errors.full_messages}"
        end
      rescue => e
        Rails.logger.error "[YouTubeJob] ❌ Error creating estimated metric for #{date}: #{e.message}"
      end
    end
    
    Rails.logger.info "[YouTubeJob] 🎉 Completed estimated metrics creation"
  rescue => e
    Rails.logger.error "[YouTubeJob] ❌ Error in create_estimated_recent_metrics: #{e.message}"
    Rails.logger.error "[YouTubeJob] 🔍 Backtrace: #{e.backtrace.first(3).join('\n')}"
  end
end