class DataIntegrityWatchdogJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  WINDOW_DAYS = 28

  def perform
    Subscription.active.where(platform: 'youtube').find_each do |sub|
      user = sub.user
      end_date = Date.yesterday
      start_date = end_date - (WINDOW_DAYS - 1).days
      records = YoutubeDailyMetric.where(user: user, analytics_date: start_date..end_date)

      # Identify missing or zero-view days (possible stale)
      suspect_dates = []
      (start_date..end_date).each do |d|
        m = records.find { |r| r.analytics_date == d }
        suspect_dates << d if m.nil? || m.views.to_i.zero?
      end

      next if suspect_dates.empty?

      Rails.logger.warn "[Watchdog] user=#{user.id} suspect_dates=#{suspect_dates.join(',')}"
      begin
        YoutubeDailyMetricsService.new(user).send(:fetch_missing_days_from_youtube, suspect_dates)
      rescue => e
        Rails.logger.error "[Watchdog] fetch error user=#{user.id}: #{e.message}"
      end
    end
  end
end 