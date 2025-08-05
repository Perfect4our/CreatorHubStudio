class FetchYoutubeAnalyticsJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  WINDOW_DAYS = 28

  # Entry point – invoked by Sidekiq Scheduler daily at 3am
  def perform(user_id = nil, job_status_id = nil)
    Rails.logger.info "[YouTubeJob] 🔄 FetchYouTubeAnalyticsJob started"

    scope = user_id.present? ? User.where(id: user_id) : users_with_youtube
    scope.find_each(batch_size: 100) do |user|
      process_user(user, job_status_id)
      # Detect spikes after metrics ensured
      begin
        YoutubeSpikeDetectorService.new(user).detect_spikes!
      rescue => e
        Rails.logger.error "[YouTubeJob] Spike detection failed for user ##{user.id}: #{e.message}"
      end
    end

    Rails.logger.info "[YouTubeJob] ✅ FetchYouTubeAnalyticsJob completed"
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

    subscription = user.subscriptions.active.find_by(platform: 'youtube')
    unless subscription
      Rails.logger.warn "[YouTubeJob] Skipping user ##{user.id} – no active YouTube subscription"
      job_status&.mark_failed("No active YouTube subscription found")
      return
    end

    # Force refresh: fetch last 28 days of data regardless of existing status
    Rails.logger.info "[YouTubeJob] 🔄 Force refreshing last 28 days for user ##{user.id}"
    
    end_date = Date.yesterday
    start_date = end_date - 27.days
    
    service = YoutubeService.new(subscription)
    if service.analytics_api_available?
      begin
        # Force fetch fresh data for the last 28 days
        service.fetch_and_store_analytics_data(start_date, end_date)
        Rails.logger.info "[YouTubeJob] ✅ Successfully refreshed data for user ##{user.id}"

        # === NEW: Safe upsert youtube_daily_metrics from youtube_analytics_data ===
        analytics_data = subscription.youtube_analytics_data.where(date: start_date..end_date)
        analytics_data.each do |row|
          safe_upsert_daily_metric(
            user_id: user.id,
            subscription_id: subscription.id,
            analytics_date: row.date,
            views: row.views,
            watch_time_hours: row.estimated_minutes_watched.to_f / 60.0,
            subscribers: row.net_subscribers,
            revenue: row.estimated_revenue.to_f,
            api_status: YoutubeDailyMetric.api_statuses[:success],
            error_message: nil
          )
        end
        # === END NEW ===

        # Check if new data was actually fetched
        new_metrics = YoutubeDailyMetric.where(user: user, analytics_date: start_date..end_date, api_status: 'success')
        if new_metrics.any?
          job_status&.mark_success("Successfully refreshed #{new_metrics.count} days of data")
        else
          job_status&.mark_no_new_data("No new data available from YouTube")
        end
      rescue => e
        Rails.logger.error "[YouTubeJob] ❌ Failed to refresh data for user ##{user.id}: #{e.message}"
        job_status&.mark_failed("Failed to refresh data: #{e.message}")
        log_error(user, e, 'force_refresh')
      end
    else
      Rails.logger.warn "[YouTubeJob] ⚠️ Analytics API not available for user ##{user.id}"
      job_status&.mark_failed("Analytics API not available")
    end

    # Also fetch snapshots for estimation
    begin
      YoutubeViewSnapshotJob.perform_async(user.id)
    rescue => e
      Rails.logger.error "[YouTubeJob] ❌ Failed to trigger snapshot job for user ##{user.id}: #{e.message}"
    end

  rescue => e
    job_status&.mark_failed("Job failed: #{e.message}")
    log_error(user, e, 'process_user')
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
end 