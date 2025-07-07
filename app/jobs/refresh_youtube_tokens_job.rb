class RefreshYoutubeTokensJob
  include Sidekiq::Job
  sidekiq_options retry: 5, queue: :default

  FAILURE_THRESHOLD = 3

  def perform
    Subscription.active.by_platform('youtube').find_each do |sub|
      next unless sub.expires_at.present? && sub.expires_at < 10.minutes.from_now

      begin
        user = sub.user
        success = YoutubeTokenRefresherService.refresh!(user)
        puts "[YouTube::Refresh] Refreshed token for user #{user.id}" if success
        unless success
          increment_failure!(sub)
        else
          sub.update(token_refresh_failures: 0) if sub.respond_to?(:token_refresh_failures)
        end
      rescue => e
        Rails.logger.error "RefreshYoutubeTokensJob error sub ##{sub.id}: #{e.message}"
        increment_failure!(sub)
      end
    end
  end

  private

  def increment_failure!(sub)
    if sub.respond_to?(:token_refresh_failures)
      sub.increment!(:token_refresh_failures)
      if sub.token_refresh_failures >= FAILURE_THRESHOLD
        sub.update(active: false)
        # TODO: enqueue mailer to notify user
        Rails.logger.warn "Subscription ##{sub.id} disabled due to repeated token refresh failures"
      end
    end
  end
end 