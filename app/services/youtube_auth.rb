class YoutubeAuth
  REFRESH_THRESHOLD = 5.minutes

  # Ensure current user's active YouTube subscription has a valid (non-expiring) token.
  # Returns true if token is fresh (either still valid or refreshed successfully).
  # DEPRECATED: Use ensure_fresh_token_for(subscription) for multi-channel support
  def self.ensure_fresh_token(user)
    sub = user.subscriptions.active.find_by(platform: "youtube")
    return false unless sub
    ensure_fresh_token_for(sub)
  end

  # Ensure a specific subscription has a valid (non-expiring) token.
  # This is the preferred method for multi-channel/multi-account support.
  def self.ensure_fresh_token_for(subscription)
    return false unless subscription&.platform == "youtube"
    return false unless subscription.active?

    # If expires_at missing assume fresh (legacy subs)
    return true unless subscription.respond_to?(:expires_at) && subscription.expires_at.present?

    if subscription.expires_at < REFRESH_THRESHOLD.from_now
      Rails.logger.info "[YouTube::Auth] Token for subscription ##{subscription.id} (#{subscription.account_name}) expires in <5min. Attempting refresh."
      success = refresh_subscription_token(subscription)
      if success
        Rails.logger.info "[YouTube::Auth] Token refreshed successfully for subscription ##{subscription.id}."
        return true
      else
        Rails.logger.warn "[YouTube::Auth] Token refresh failed for subscription ##{subscription.id}."
        # Mark potential lockout flag if multiple failures
        if subscription.respond_to?(:token_refresh_failures) && subscription.token_refresh_failures.to_i >= 2
          subscription.update_column(:youtube_token_expired_at, Time.current) if subscription.has_attribute?(:youtube_token_expired_at)
        end
        return false
      end
    end

    true
  rescue => e
    Rails.logger.error "[YouTube::Auth] ensure_fresh_token_for error subscription ##{subscription&.id}: #{e.message}"
    false
  end

  private

  # Refresh a specific subscription's token using its own refresh_token
  def self.refresh_subscription_token(subscription)
    return false unless subscription.refresh_token.present?

    begin
      youtube_service = YoutubeService.new(subscription)
      result = youtube_service.refresh_access_token_if_needed
      result
    rescue => e
      Rails.logger.error "[YouTube::Auth] Failed to refresh token for subscription ##{subscription.id}: #{e.message}"
      false
    end
  end
end
