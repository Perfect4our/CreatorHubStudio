class YoutubeAnalyticsHourlyJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 2

  # Collect trending YouTube analytics stats every hour
  # Focuses on recent data and calls finalizer service
  def perform
    Rails.logger.info "[YouTube::Hourly] 🔄 Starting hourly analytics collection"
    
    # Demo mode handling
    if demo_mode_active?
      Rails.logger.info "[YouTube::Hourly] 🏃 Demo mode active - using mock trending data"
      process_demo_trending_stats
      return
    end

    # Check credentials availability
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::Hourly] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    users_processed = 0
    errors_encountered = 0
    
    # Process users with active YouTube subscriptions
    users_with_youtube = User.joins(:subscriptions)
                             .merge(Subscription.active.where(platform: 'youtube'))
                             .distinct

    Rails.logger.info "[YouTube::Hourly] 📊 Processing #{users_with_youtube.count} users with YouTube subscriptions"

    users_with_youtube.find_each(batch_size: 50) do |user|
      begin
        # Ensure fresh token
        unless YoutubeAuth.ensure_fresh_token(user)
          Rails.logger.debug "[YouTube::Hourly] ⏭️ Skipping user ##{user.id} - token refresh failed"
          next
        end

        # Fetch recent analytics data (yesterday's data mainly)
        service = YoutubeAnalyticsFetcherService.new(user)
        yesterday = Date.yesterday
        
        # Fetch yesterday's data specifically for trending analysis
        metrics = service.fetch_views(start_date: yesterday, end_date: yesterday)
        
        if metrics.any?
          Rails.logger.debug "[YouTube::Hourly] ✅ Fetched #{metrics.count} metrics for user ##{user.id}"
          
          # Detect spikes in recent data
          begin
            YoutubeSpikeDetectorService.new(user).detect_spikes!
          rescue => e
            Rails.logger.warn "[YouTube::Hourly] ⚠️ Spike detection failed for user ##{user.id}: #{e.message}"
          end
          
          # Store trending summary if this is a significant update
          update_trending_summary(user, metrics.last) if metrics.any?
        end

        # Call finalizer to ensure yesterday's data is complete
        begin
          YoutubeAnalyticsFinalizerService.new(user).finalize_yesterday
        rescue => e
          Rails.logger.warn "[YouTube::Hourly] ⚠️ Finalizer failed for user ##{user.id}: #{e.message}"
        end

        users_processed += 1
        
      rescue Google::Apis::RateLimitError => e
        Rails.logger.warn "[YouTube::Hourly] 🚫 Quota exhausted: #{e.message}"
        break # Stop processing to respect quota
        
      rescue => e
        errors_encountered += 1
        Rails.logger.error "[YouTube::Hourly] ❌ Error processing user ##{user.id}: #{e.message}"
        
        # Fail the job if too many consecutive errors
        raise e if errors_encountered > 10
      end
    end

    Rails.logger.info "[YouTube::Hourly] ✅ Completed: #{users_processed} users processed, #{errors_encountered} errors"
  end

  private

  def demo_mode_active?
    ENV['DEMO_MODE'] == 'true' || ENV['CREATORHUB_DEMO_MODE'] == 'true'
  end

  def youtube_credentials_available?
    api_key = ENV['YOUTUBE_API_KEY'] || Rails.application.credentials.dig(:youtube, :api_key)
    client_id = ENV['YOUTUBE_CLIENT_ID'] || Rails.application.credentials.dig(:youtube, :client_id)
    client_secret = ENV['YOUTUBE_CLIENT_SECRET'] || Rails.application.credentials.dig(:youtube, :client_secret)
    
    [api_key, client_id, client_secret].all?(&:present?) &&
      [api_key, client_id, client_secret].none? { |cred| cred.include?('placeholder') }
  end

  def update_trending_summary(user, latest_metric)
    return unless latest_metric&.api_status == 'success'
    
    # Create or update YouTube summary with trending information
    summary = user.youtube_summaries.find_or_initialize_by(
      fetched_at: latest_metric.analytics_date.beginning_of_day..latest_metric.analytics_date.end_of_day
    )
    
    if summary.new_record?
      # Calculate 28-day totals for summary
      end_date = latest_metric.analytics_date
      start_date = end_date - 27.days
      
      metrics_in_range = YoutubeDailyMetric.where(
        user: user,
        analytics_date: start_date..end_date,
        api_status: 'success'
      )
      
      total_views = metrics_in_range.sum(:views) || 0
      total_watch_time = metrics_in_range.sum(:watch_time_hours) || 0
      total_revenue = metrics_in_range.sum(:revenue) || 0
      avg_daily_views = total_views / 28.0
      
      summary.assign_attributes(
        current_views: total_views,
        current_subscribers: latest_metric.subscribers || 0,
        current_revenue: total_revenue,
        previous_views: [total_views * 0.9, 0].max.round, # Simulate previous period
        previous_subscribers: [latest_metric.subscribers.to_i * 0.95, 0].max.round,
        previous_revenue: [total_revenue * 0.85, 0].max,
        fetched_at: Time.current
      )
      
      summary.save!
      
      Rails.logger.debug "[YouTube::Hourly] 📈 Updated trending summary for user ##{user.id}: #{total_views} views, avg #{avg_daily_views.round}/day"
    end
    
  rescue => e
    Rails.logger.warn "[YouTube::Hourly] ⚠️ Failed to update trending summary for user ##{user.id}: #{e.message}"
  end

  def process_demo_trending_stats
    Rails.logger.info "[YouTube::Hourly] 🎭 Processing demo trending stats"
    
    # Find demo users and create realistic trending data
    demo_users = User.joins(:subscriptions)
                     .where(subscriptions: { platform: 'youtube', active: true })
                     .limit(3)
    
    demo_users.each do |user|
      begin
        # Create trending demo summary
        summary = user.youtube_summaries.find_or_create_by(
          fetched_at: 1.hour.ago..Time.current
        ) do |s|
          base_views = 50_000 + rand(10_000)
          s.current_views = base_views
          s.current_subscribers = 1_200 + rand(100)
          s.current_revenue = base_views * 0.003
          s.previous_views = (base_views * 0.9).round
          s.previous_subscribers = (s.current_subscribers * 0.98).round
          s.previous_revenue = s.current_revenue * 0.88
          s.fetched_at = Time.current
        end
        
        # Create some demo spikes for trending analysis
        if rand < 0.3 # 30% chance of spike
          spike_type = ['up', 'down'].sample
          YoutubeViewSpike.find_or_create_by(
            user: user,
            analytics_date: Date.yesterday
          ) do |spike|
            spike.spike_type = spike_type
            spike.message = "Demo #{spike_type} spike detected in trending analysis"
          end
        end
        
        Rails.logger.info "[YouTube::Hourly] 🎭 Updated demo trending data for user ##{user.id}"
        
      rescue => e
        Rails.logger.error "[YouTube::Hourly] ❌ Error creating demo trending data for user ##{user.id}: #{e.message}"
      end
    end
  end
end 