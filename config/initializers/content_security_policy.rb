# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

Rails.application.configure do
  # Enable CSP in both production and development for OAuth compatibility
  # CSP violations will be reported but not blocked in development
  if Rails.env.production? || Rails.env.development?
    config.content_security_policy do |policy|
      policy.default_src :self, :https
      policy.script_src :self, :https, :unsafe_inline, "https://cdn.jsdelivr.net", "https://d3js.org", "https://cdnjs.cloudflare.com", "https://app.posthog.com"
      policy.connect_src :self, :https, "https://app.posthog.com"
      policy.style_src :self, :https, :unsafe_inline
      policy.img_src :self, :https, :data
            policy.font_src :self, :https, :data
      policy.object_src  :none
      
      # Frame sources for embedded content (OAuth, YouTube embeds, etc.)
      policy.frame_src   :self, :https,
                        "https://*.youtube.com",
                        "https://*.tiktok.com",
                        "https://*.instagram.com",
                        "https://*.facebook.com",
                        "https://*.twitter.com",
                        "https://*.linkedin.com",
                        "https://*.twitch.tv",
                        "https://accounts.google.com",
                        "https://accounts.youtube.com",
                        "https://oauth2.googleapis.com",
                        "https://oauth.googleusercontent.com",
                        "https://content.googleapis.com",
                        "https://www.googleapis.com"

      # Frame ancestors for OAuth flows (allow Google to frame our pages)
      policy.frame_ancestors :self, :https,
                            "https://accounts.google.com",
                            "https://accounts.youtube.com",
                            "https://oauth2.googleapis.com",
                            "https://oauth.googleusercontent.com",
                            "https://content.googleapis.com",
                            "https://www.googleapis.com"
      
      # Media sources for video/audio
      policy.media_src   :self, :https, :data, :blob
      
      # Worker sources for service workers
      policy.worker_src  :self, :blob
      
      # Manifest source for PWA
      policy.manifest_src :self
      
      # Violation reporting
      policy.report_uri "/csp-violation-report-endpoint"
    end

    # Disable nonce generation for now to allow PostHog inline scripts
    # config.content_security_policy_nonce_generator = ->(request) { 
    #   SecureRandom.base64(32) 
    # }
    # config.content_security_policy_nonce_directives = %w(script-src style-src)
    
    # CSP mode - Temporarily set to report-only for OAuth debugging
    config.content_security_policy_report_only = true
    Rails.logger.info "📊 CSP in report-only mode for OAuth compatibility"
  end
end
