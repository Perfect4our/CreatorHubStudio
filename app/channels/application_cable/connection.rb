module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      self.current_user = find_verified_user
    end

    private

    def find_verified_user
      begin
        # Try Warden first (primary authentication)
        if verified_user = env['warden']&.user
          Rails.logger.debug "[ActionCable] ✅ User #{verified_user.id} authenticated via Warden"
          return verified_user
        end
        
        # Fallback: Try session-based authentication (for development)
        if session_user_id = request.session['warden.user.user.key']&.first&.first
          if verified_user = User.find_by(id: session_user_id)
            Rails.logger.debug "[ActionCable] ✅ User #{verified_user.id} authenticated via session fallback"
            return verified_user
          end
        end
        
        # Final fallback: Try cookies (for development)
        if cookies = request.cookie_jar
          # Check for remember_user_token or similar
          cookies.each do |name, value|
            if name.to_s.include?('remember') && name.to_s.include?('user')
              Rails.logger.debug "[ActionCable] Found potential auth cookie: #{name}"
              # You could decode the remember token here if needed
            end
          end
        end
        
        Rails.logger.warn "[ActionCable] ❌ No authenticated user found (tried Warden, session, cookies)"
        Rails.logger.debug "[ActionCable] Available cookies: #{request.cookie_jar.to_h.keys}"
        Rails.logger.debug "[ActionCable] Session keys: #{request.session.keys rescue 'none'}"
        reject_unauthorized_connection
      rescue => e
        Rails.logger.error "[ActionCable] Authentication error: #{e.message}"
        reject_unauthorized_connection
      end
    end
  end
end
