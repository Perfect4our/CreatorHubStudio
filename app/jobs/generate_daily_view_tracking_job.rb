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

    stats = subscription.daily_stats.order(:date)
    if stats.empty?
      raise "No DailyStat data found for Subscription #{subscription.id}"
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

    DailyViewTracking.insert_all(upserts) if upserts.any?
    Rails.logger.info("[GenerateDailyViewTrackingJob] Inserted #{upserts.size} tracking rows for subscription ##{subscription.id}")
  end
end 