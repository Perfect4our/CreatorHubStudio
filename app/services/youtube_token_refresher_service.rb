class YoutubeTokenRefresherService
  # Refresh YouTube OAuth token for user’s active YouTube subscription if expired.
  # Returns true on success, false on failure.
  def self.refresh!(user)
    sub = user.subscriptions.active.find_by(platform: 'youtube')
    return false unless sub && sub.refresh_token.present?

    if sub.token_expired?
      begin
        Rails.logger.info "Refreshing YouTube token for subscription \\#{sub.id} (user \\#{user.id})"
        YoutubeService.new(sub).refresh_token
        true
      rescue => e
        Rails.logger.error "YoutubeTokenRefresherService error for user \\#{user.id}: \\#{e.message}"
        false
      end
    else
      # Token still valid, nothing to do
      true
    end
  end
end 