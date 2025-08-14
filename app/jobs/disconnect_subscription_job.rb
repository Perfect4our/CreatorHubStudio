require 'net/http'
require 'uri'
class DisconnectSubscriptionJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 2

  # Safely disconnect a subscription without blocking the web request.
  # Steps:
  # 1) Revoke provider tokens if supported
  # 2) Mark subscription inactive and clear credentials
  # 3) Clear queued Sidekiq jobs tied to this subscription
  # 4) Soft-delete dependent analytics if requested (optional)
  # Sidekiq passes positional args; use a positional default, not keyword arg
  def perform(subscription_id, hard_delete = false)
    subscription = Subscription.find_by(id: subscription_id)
    return unless subscription

    platform = subscription.platform
    user = subscription.user

    Rails.logger.info "[Disconnect] Starting disconnect for subscription ##{subscription.id} (#{platform}) for user ##{user.id}"

    begin
      # Step 1: Revoke tokens if supported
      revoke_tokens_if_supported(subscription)

      # Step 2: Mark inactive and clear credentials
      subscription.update_columns(
        active: false,
        auth_token: nil,
        refresh_token: nil,
        expires_at: nil,
        scope: nil,
        initial_jobs_enqueued: false,
        updated_at: Time.current
      )

      # Step 3: Clear queued jobs for this subscription
      clear_queued_jobs_for_subscription(subscription.id)

      # Track disconnection
      begin
        PosthogService.track_platform_disconnection(user: user, platform: platform)
      rescue => e
        Rails.logger.warn "[Disconnect] PostHog disconnection tracking failed: #{e.message}"
      end

      # Step 4: Hard delete the subscription record and all analytics
      if hard_delete
        Rails.logger.info "[Disconnect] Hard-deleting subscription ##{subscription.id} and all data"
        subscription.destroy!
      else
        Rails.logger.info "[Disconnect] Subscription ##{subscription.id} marked inactive (soft delete)"
      end

      Rails.logger.info "[Disconnect] Completed disconnect for subscription ##{subscription.id}"
    rescue => e
      Rails.logger.error "[Disconnect] Error disconnecting subscription ##{subscription&.id}: #{e.message}"
    end
  end

  private

  def revoke_tokens_if_supported(subscription)
    case subscription.platform
    when 'youtube'
      # Attempt to revoke Google tokens via OAuth2 revoke endpoint
      # Revoke both refresh_token (preferred) and access_token as fallback
      tokens = [subscription.refresh_token, subscription.auth_token].compact.uniq
      tokens.each do |token|
        begin
          uri = URI.parse('https://oauth2.googleapis.com/revoke')
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          req = Net::HTTP::Post.new(uri.request_uri)
          req.set_form_data({ token: token })
          res = http.request(req)
          Rails.logger.info "[Disconnect] YouTube token revoke status (#{token == subscription.refresh_token ? 'refresh' : 'access'}): #{res.code}"
        rescue => e
          Rails.logger.warn "[Disconnect] Failed to revoke YouTube token: #{e.message}"
        end
      end
    when 'tiktok'
      # TODO: Implement TikTok revoke if needed
    else
      # No-op for other platforms
    end
  end

  def clear_queued_jobs_for_subscription(subscription_id)
    require 'sidekiq/api'

    targets = [Sidekiq::Queue.new('default'), Sidekiq::RetrySet.new, Sidekiq::ScheduledSet.new]
    targets.each do |set|
      set.each do |job|
        begin
          klass = job.respond_to?(:klass) ? job.klass : job.item['class']
          args = job.respond_to?(:args) ? job.args : job.item['args']
          next unless args.is_a?(Array) && args.first == subscription_id

          if %w[FetchYoutubeAnalyticsJob FetchYoutubeVideosJob YoutubeViewSnapshotJob GenerateDailyViewTrackingJob].include?(klass)
            Rails.logger.info "[Disconnect] Removing queued job #{klass} for subscription ##{subscription_id}"
            job.delete
          end
        rescue => e
          Rails.logger.warn "[Disconnect] Failed to inspect/delete job: #{e.message}"
        end
      end
    end
  end
end


