# frozen_string_literal: true

class YoutubeAnalyticsFinalizerService
  ROLLING_DAYS = 28

  def initialize(user)
    @user = user
    @subscription = user.subscriptions.active.find_by(platform: 'youtube')
  end

  # Public: Ensure yesterday's metrics are finalized using a fallback date
  def finalize_yesterday
    date = Time.zone.yesterday # fallback if user method doesn’t exist
    Rails.logger.info "[YT::Finalizer] Using fallback date #{date}"

    finalize_date(date)
  end

  # Public: Finalize metrics for a specific date
  def finalize_date(date)
    return nil unless @subscription

    metric = YoutubeDailyMetric.find_by(user: @user, analytics_date: date)
    return metric if metric&.api_status == 'success'

    metrics_service = YoutubeDailyMetricsService.new(@user)
    metrics_service.get_last_28_days # fetches & fills missing days

    metric = YoutubeDailyMetric.find_by(user: @user, analytics_date: date)
    unless metric&.api_status == 'success'
      Rails.logger.warn "FinalizeYoutubeDailyMetricsJob: Data for #{date} still unavailable for user ##{@user.id}"
    end

    metric
  rescue => e
    Rails.logger.error "YoutubeAnalyticsFinalizerService error for user ##{@user.id}: #{e.message}"
    nil
  end
end 