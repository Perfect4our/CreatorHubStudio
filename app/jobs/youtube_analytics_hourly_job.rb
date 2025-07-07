class YoutubeAnalyticsHourlyJob
  include Sidekiq::Job
  sidekiq_options retry: 5, queue: :default

  def perform
    User.joins(:subscriptions).merge(Subscription.active.by_platform('youtube')).distinct.find_each do |user|
      begin
        YoutubeTokenRefresherService.refresh!(user)
        YoutubeAnalyticsFetcherService.new(user).fetch_views(start_date: Date.yesterday, end_date: Date.yesterday)
      rescue => e
        Rails.logger.error "YoutubeAnalyticsHourlyJob failed for user \\#{user.id}: \\#{e.message}"
      end
    end
  end
end 