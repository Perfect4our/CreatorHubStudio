# frozen_string_literal: true

class YoutubeAnalyticsFinalizerService
  ROLLING_DAYS = 28

  def initialize(user)
    @user = user
    @subscription = user.subscriptions.active.find_by(platform: 'youtube')
  end

  # Public: Ensure yesterday's metrics are present & marked success.
  # Returns the YoutubeDailyMetric record (or nil if subscription missing)
  def finalize_yesterday
    return nil unless @subscription

    target_date = @user.yesterday_in_timezone

    metric = YoutubeDailyMetric.find_by(user: @user, analytics_date: target_date)

    # Nothing to do if we already have success
    return metric if metric&.api_status == 'success'

    # Use existing rolling service to fill gaps – it handles upsert & status
    metrics_service = YoutubeDailyMetricsService.new(@user)
    metrics_service.get_last_28_days # fetches & fills missing days

    # Reload metric after fetch
    metric = YoutubeDailyMetric.find_by(user: @user, analytics_date: target_date)

    unless metric&.api_status == 'success'
      Rails.logger.warn "FinalizeYoutubeDailyMetricsJob: Data for #{target_date} still unavailable for user ##{@user.id}"
    end

    metric
  rescue => e
    Rails.logger.error "YoutubeAnalyticsFinalizerService error for user ##{@user.id}: #{e.message}"
    nil
  end
end 