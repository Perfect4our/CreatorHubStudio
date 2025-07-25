class YoutubeTokenRefresherService
  # Refresh YouTube OAuth token for user's active YouTube subscription if expired.
  # Returns hash with success status and error details.
  def self.refresh!(user)
    sub = user.subscriptions.active.find_by(platform: 'youtube')
    return { success: false, error: 'no_subscription', message: 'No active YouTube subscription found.' } unless sub
    return { success: false, error: 'no_refresh_token', message: 'No refresh token available.' } unless sub.refresh_token.present?

    if sub.token_expired?
      begin
        Rails.logger.info "Refreshing YouTube token for subscription \\#{sub.id} (user \\#{user.id})"
        result = YoutubeService.new(sub).refresh_token
        
        # Handle new return format from YoutubeService
        if result.is_a?(Hash)
          return result
        else
          # Legacy return format (boolean) - assume success if truthy
          return { success: !!result }
        end
      rescue => e
        Rails.logger.error "YoutubeTokenRefresherService error for user \\#{user.id}: \\#{e.message}"
        return { 
          success: false, 
          error: 'service_error',
          recoverable: true,
          message: "Service error: #{e.message}"
        }
      end
    else
      # Token still valid, nothing to do
      return { success: true, message: 'Token still valid, no refresh needed.' }
    end
  end
end 