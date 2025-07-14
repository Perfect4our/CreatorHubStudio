class DailyYoutubeSyncJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Runs nightly (configured via config/recurring.yml)
  # For each active YouTube subscription, ensure the last 28-day metrics window is populated.
  def perform
    Rails.logger.info "🔄 Running DailyYoutubeSyncJob..."

    subscriptions = Subscription.where(platform: 'youtube', active: true)
    Rails.logger.info "Processing #{subscriptions.count} YouTube subscriptions"

    subscriptions.find_each do |sub|
      begin
        user = sub.user
        service = YoutubeDailyMetricsService.new(user)
        metrics = service.get_last_28_days

        missing = metrics.select { |m| m.api_status != 'success' }
        Rails.logger.info "Subscription ##{sub.id}: synced #{metrics.count} days (missing: #{missing.count})"
      rescue => e
        Rails.logger.error "DailyYoutubeSyncJob error for subscription ##{sub.id}: #{e.message}"
        YoutubeApiLog.create!(
          user: sub.user,
          operation: 'daily_sync_job',
          analytics_date: nil,
          error_message: e.message,
          metadata: { subscription_id: sub.id }
        ) rescue nil
      end
    end

    Rails.logger.info "✅ DailyYoutubeSyncJob completed"
  end
end 