module DemoModeHelper
  # Returns true if demo mode flag is enabled and user id matches demo user
  def demo_mode?
    # If there is a current_user, their preference overrides the global ENV flag.
    if defined?(current_user) && current_user.present?
      return current_user.demo_mode?
    end

    begin
      DemoMode.enabled?
    rescue NameError
      # Fallback if DemoMode module isn't loaded
      ENV['CREATORHUB_DEMO_MODE'] == 'true'
    end
  end
end

# Include in views
action_controller = defined?(ActionController::Base) ? ActionController::Base : ApplicationController
action_controller.helper DemoModeHelper 