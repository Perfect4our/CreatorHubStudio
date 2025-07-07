class YoutubeAnalyticsFetcherService
  WINDOW_DAYS = 28

  def initialize(user)
    @user = user
    @subscription = user.subscriptions.active.find_by(platform: 'youtube')
  end

  # Public: Fetch daily views between start_date and end_date (inclusive) via YouTubeService
  # and persist into YoutubeDailyMetric.
  # Returns array of YoutubeDailyMetric records.
  def fetch_views(start_date:, end_date:)
    return [] unless @subscription && start_date && end_date

    service = YoutubeService.new(@subscription)
    unless service.analytics_api_available?
      Rails.logger.warn "YouTube Analytics API not available for subscription \\#{@subscription.id}"
      return []
    end

    begin
      service.fetch_and_store_analytics_data(start_date, end_date)
    rescue => e
      Rails.logger.error "YoutubeAnalyticsFetcherService error for user \\#{@user.id}: \\#{e.message}"
    end

    YoutubeDailyMetric.where(user: @user, analytics_date: start_date..end_date).order(:analytics_date)
  end
end 