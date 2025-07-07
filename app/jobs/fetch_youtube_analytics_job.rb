class FetchYouTubeAnalyticsJob < ApplicationJob
  queue_as :default

  WINDOW_DAYS = 28

  # Entry point – invoked by Sidekiq Scheduler daily at 3am
  def perform(user_id = nil)
    Rails.logger.info "[YouTubeJob] 🔄 FetchYouTubeAnalyticsJob started"

    scope = user_id.present? ? User.where(id: user_id) : users_with_youtube
    scope.find_each(batch_size: 100) do |user|
      process_user(user)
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

  def process_user(user)
    Rails.logger.info "[YouTubeJob] ▶️  User ##{user.id} (#{user.email})"

    subscription = user.subscriptions.active.find_by(platform: 'youtube')
    unless subscription
      Rails.logger.warn "[YouTubeJob] Skipping user ##{user.id} – no active YouTube subscription"
      return
    end

    # Use existing service to load / fill metrics window
    metrics_service = YoutubeDailyMetricsService.new(user)
    metrics = metrics_service.get_last_28_days

    missing_or_stale = metrics.select { |m| m.api_status != 'success' }
    Rails.logger.info "[YouTubeJob] User ##{user.id} – #{missing_or_stale.count} missing/stale days"

    # Mark today as unavailable (YouTube usually reports with 1-2 day delay)
    mark_today_unavailable(user)

  rescue => e
    log_error(user, e, 'process_user')
  end

  # Helper: explicitly write a placeholder for today to keep dataset contiguous
  def mark_today_unavailable(user)
    today = Time.zone.today
    YoutubeDailyMetric.upsert({
      user_id: user.id,
      analytics_date: today,
      api_status: 'missing',
      error_message: 'Data not yet available',
      created_at: Time.current,
      updated_at: Time.current
    }, unique_by: :index_yt_daily_metrics_on_user_and_date)
  rescue => e
    log_error(user, e, 'mark_today_unavailable')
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
  def store_youtube_metric(user, date, metric_hash, status = 'valid')
    YoutubeDailyMetric.upsert({
      user_id: user.id,
      analytics_date: date,
      views: metric_hash[:views],
      watch_time_hours: metric_hash[:watch_time_minutes].to_f / 60.0,
      subscribers: metric_hash[:subscribers],
      revenue: metric_hash[:revenue_cents].to_f / 100.0,
      api_status: status,
      error_message: nil,
      created_at: Time.current,
      updated_at: Time.current
    }, unique_by: :index_yt_daily_metrics_on_user_and_date)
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
end 