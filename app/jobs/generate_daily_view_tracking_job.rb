class GenerateDailyViewTrackingJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Rebuild DailyViewTracking records from DailyStat for a subscription.
  # @param subscription_id [Integer]
  def perform(subscription_id)
    subscription = Subscription.find_by(id: subscription_id)

    unless subscription
      Rails.logger.warn("[GenerateDailyViewTrackingJob] Subscription #{subscription_id} not found")
      return
    end

    Rails.logger.info("[GenerateDailyViewTrackingJob] Rebuilding DailyViewTracking for subscription ##{subscription.id}")

    # Purge existing rows to keep job idempotent
    deleted = subscription.daily_view_trackings.delete_all
    Rails.logger.info("[GenerateDailyViewTrackingJob] Deleted #{deleted} existing tracking rows")

    # For YouTube subscriptions, use YoutubeDailyMetric instead of DailyStat
    if subscription.platform == 'youtube'
      metrics = subscription.youtube_daily_metrics.order(:analytics_date)
      if metrics.empty?
        Rails.logger.warn("[GenerateDailyViewTrackingJob] No YoutubeDailyMetric data found for YouTube subscription #{subscription.id}, skipping")
        return
      end

      upserts = metrics.map do |metric|
        {
          subscription_id: subscription.id,
          tracked_date:    metric.analytics_date,
          platform:        subscription.platform,
          total_views:     metric.views || 0,
          total_subscribers: metric.subscribers || 0,
          daily_view_gain: metric.views || 0, # For YouTube this represents daily views
          daily_subscriber_gain: metric.subscribers || 0,
          estimated_revenue: metric.revenue || 0.0,
          created_at: Time.current,
          updated_at: Time.current
        }
      end
    else
      # For other platforms, use DailyStat
      stats = subscription.daily_stats.order(:date)
      if stats.empty?
        Rails.logger.warn("[GenerateDailyViewTrackingJob] No DailyStat data found for subscription #{subscription.id}, skipping")
        return
      end

      upserts = stats.map do |stat|
        {
          subscription_id: subscription.id,
          tracked_date:    stat.date,
          platform:        subscription.platform,
          total_views:     stat.views || 0,
          total_subscribers: stat.followers || 0,
          daily_view_gain: stat.views || 0,          # first estimate – refined by TrackDailyViewsJob later
          daily_subscriber_gain: stat.followers || 0,
          estimated_revenue: stat.revenue || 0,
          created_at: Time.current,
          updated_at: Time.current
        }
      end
    end

    DailyViewTracking.insert_all(upserts) if upserts.any?
    Rails.logger.info("[GenerateDailyViewTrackingJob] Inserted #{upserts.size} tracking rows for subscription ##{subscription.id}")
  end
end 