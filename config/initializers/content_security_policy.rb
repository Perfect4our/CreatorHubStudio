# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

Rails.application.configure do
  # Only enable CSP in production to avoid development issues
  if Rails.env.production?
    config.content_security_policy do |policy|
      policy.default_src :self, :https
      # Allow PostHog inline scripts with unsafe-inline for production analytics
      policy.script_src  :self, :https, :unsafe_inline, 'https://cdn.jsdelivr.net', 'https://d3js.org', 'https://cdnjs.cloudflare.com', 'https://app.posthog.com', 'https://us-assets.i.posthog.com'
      policy.style_src   :self, :https, :unsafe_inline
      policy.img_src     :self, :https, :data
      # PostHog connects to multiple endpoints
      policy.connect_src :self, :https, 'https://app.posthog.com', 'https://us.i.posthog.com', 'https://us-assets.i.posthog.com'
      
      policy.font_src    :self, :https, :data
      policy.object_src  :none
      
      # Frame sources for embedded content (YouTube, TikTok embeds, etc.)
      policy.frame_src   :self, :https,
                        "https://*.youtube.com",
                        "https://*.tiktok.com",
                        "https://*.instagram.com",
                        "https://*.facebook.com",
                        "https://*.twitter.com",
                        "https://*.linkedin.com",
                        "https://*.twitch.tv"
      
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
    
    # Enforce CSP in production
    config.content_security_policy_report_only = false
  else
    # Development: No CSP to avoid blocking issues
    Rails.logger.info "🔧 CSP disabled in development environment for easier debugging"
  end
end
