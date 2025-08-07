class ApplicationController < ActionController::Base
  include DemoDataUtils
  helper DemoDataUtils
  include DemoModeHelper
  helper DemoModeHelper
  # Browser compatibility - temporarily disabled to avoid 406 errors
  # allow_browser versions: :modern

  # CSRF protection
  protect_from_forgery with: :exception
  
  # Add Devise authentication helper
  def authenticate_user!
    redirect_to new_user_session_path unless user_signed_in?
  end
  
  # Skip CSRF for CSP violation reports (they come from browser, not user forms)
  skip_before_action :verify_authenticity_token, only: [:csp_report]

  # Devise helpers
  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :track_user_activity, unless: :skip_activity_tracking?
  before_action :set_api_keys
  before_action :enforce_subscription_selection, unless: :skip_subscription_enforcement?

  # Check if user is admin
  def admin_user?
    user_signed_in? && current_user&.admin?
  end
  helper_method :admin_user?

  # CSP violation reporting endpoint for production security monitoring
  def csp_report
    report = request.body.read
    Rails.logger.warn("CSP violation: #{report}")
    head :ok
  end

  # Dark mode styles partial endpoint
  def dark_mode_styles
    render partial: 'shared/dark_mode_styles', layout: false
  end

  protected
  
  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: [:name])
    devise_parameter_sanitizer.permit(:account_update, keys: [:name])
  end

  def track_user_activity
    # Track real-time user activity for "Online Now" counter
    return unless current_user
    
    begin
      cache_key = "active_users"
      active_users = Rails.cache.read(cache_key) || {}
      
      # Add/update user with current timestamp
      active_users[current_user.id] = Time.current
      
      # Clean up users who haven't been active in the last 5 minutes
      cutoff_time = 5.minutes.ago
      active_users = active_users.select { |id, timestamp| timestamp > cutoff_time }
      
      # Store back in cache with 6 minute expiry
      Rails.cache.write(cache_key, active_users, expires_in: 6.minutes)
    rescue => e
      Rails.logger.error "User activity tracking error: #{e.message}"
      # Don't raise the error - just log it and continue
    end
  end

  def skip_activity_tracking?
    # Skip activity tracking for analytics endpoint to prevent potential loops
    (controller_name == 'analytics' && action_name == 'track_event') ||
    # Skip activity tracking for subscription deletion for maximum speed
    (controller_name == 'subscriptions' && action_name == 'destroy')
  end

  private
  
  def set_api_keys
    @openai_api_key = ENV['OPENAI_API_KEY'] || Rails.application.credentials.dig(:openai, :api_key) || ''
  end

  def current_user_subscriptions
    return [] unless user_signed_in?
    current_user.subscriptions.active
  end
  
  def enforce_subscription_selection
    return unless user_signed_in?
    return if current_user.needs_subscription_selection? == false
    
    # Don't redirect if user is already on pricing page or related flows
    return if pricing_or_billing_page?
    
    # Don't redirect during authentication flows
    return if devise_controller?
    
    # Don't redirect for AJAX requests or API calls
    return if request.xhr? || request.format.json?
    
    # Redirect to pricing page for subscription selection
    redirect_to pricing_path, notice: 'Please choose a plan to get started with CreatorHub Studio.'
  end
  
  def skip_subscription_enforcement?
    # Skip for CSP reports and other non-user actions
    action_name == 'csp_report' ||
    # Skip for analytics tracking
    (controller_name == 'analytics' && action_name == 'track_event') ||
    # Skip for subscription deletion for maximum speed
    (controller_name == 'subscriptions' && action_name == 'destroy') ||
    # Skip for activity tracking
    skip_activity_tracking?
  end
  
  def pricing_or_billing_page?
    (controller_name == 'billing' && %w[pricing activate_free_plan create_checkout_session success cancel dev_bypass].include?(action_name)) ||
    (controller_name == 'pages' && action_name == 'pricing') ||
    request.path.start_with?('/billing')
  end
end
