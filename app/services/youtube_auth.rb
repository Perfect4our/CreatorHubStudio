class YoutubeAuth
  REFRESH_THRESHOLD = 5.minutes

  # Ensure current user’s active YouTube subscription has a valid (non-expiring) token.
  # Returns true if token is fresh (either still valid or refreshed successfully).
  def self.ensure_fresh_token(user)
    sub = user.subscriptions.active.find_by(platform: 'youtube')
    return false unless sub

    # If expires_at missing assume fresh (legacy subs)
    return true unless sub.respond_to?(:expires_at) && sub.expires_at.present?

    if sub.expires_at < REFRESH_THRESHOLD.from_now
      Rails.logger.info "[YouTube::Auth] Token for user ##{user.id} expires in <5min. Attempting refresh."
      success = YoutubeTokenRefresherService.refresh!(user)
      if success
        Rails.logger.info "[YouTube::Auth] Token refreshed successfully for user ##{user.id}."
        return true
      else
        Rails.logger.warn "[YouTube::Auth] Token refresh failed for user ##{user.id}."
        # Mark potential lockout flag if multiple failures
        if sub.respond_to?(:token_refresh_failures) && sub.token_refresh_failures.to_i >= 2
          sub.update_column(:youtube_token_expired_at, Time.current) if sub.has_attribute?(:youtube_token_expired_at)
        end
        return false
      end
    end

    true
  rescue => e
    Rails.logger.error "[YouTube::Auth] ensure_fresh_token error user ##{user.id}: #{e.message}"
    false
  end
end 