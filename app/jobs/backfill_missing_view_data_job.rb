class BackfillMissingViewDataJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Runs weekly via scheduler (Sunday 3am)
  def perform
    Subscription.active.where(platform: "youtube").find_each(batch_size: 100) do |sub|
      user = sub.user
      next unless YoutubeAuth.ensure_fresh_token_for(sub) # skip if token cannot be refreshed

      service = YoutubeDailyMetricsService.new(user, sub)
      begin
        # Look back 90 days for gaps
        end_date = Date.yesterday
        start_date = end_date - 89.days

        metrics = YoutubeDailyMetric.where(user: user, analytics_date: start_date..end_date)
        missing = (start_date..end_date).select do |d|
          m = metrics.find { |rec| rec.analytics_date == d }
          m.nil? || %w[missing pending errored].include?(m.api_status)
        end

        if missing.any?
          Rails.logger.info "[Backfill] user ##{user.id} missing_days=#{missing.size}"
          service.send(:fetch_missing_days_from_youtube, missing)
        end
      rescue => e
        Rails.logger.error "[Backfill] Error for user ##{user.id}: #{e.message}"
      end
    end
  end
end
