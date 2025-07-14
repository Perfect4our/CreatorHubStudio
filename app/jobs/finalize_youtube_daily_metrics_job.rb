# frozen_string_literal: true

class FinalizeYoutubeDailyMetricsJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Entry point – invoked by recurring schedule
  def perform
    Rails.logger.info "🔄 FinalizeYoutubeDailyMetricsJob started"

    # Find users who have at least one active YouTube subscription
    User.joins(:subscriptions)
        .merge(Subscription.active.where(platform: 'youtube'))
        .distinct
        .find_each(batch_size: 100) do |user|
      begin
        Rails.logger.info "✅ Sidekiq Finalizer job triggered for User ##{user.id}"
        YoutubeAnalyticsFinalizerService.new(user).finalize_yesterday
      rescue => e
        Rails.logger.error "❌ Sidekiq Finalizer job failed for user ##{user.id}: #{e.message}"
      end
    end

    Rails.logger.info "✅ FinalizeYoutubeDailyMetricsJob completed"
  end
end 