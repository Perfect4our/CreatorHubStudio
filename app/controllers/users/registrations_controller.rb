class Users::RegistrationsController < Devise::RegistrationsController
  before_action :configure_sign_up_params, only: [:create]
  before_action :configure_account_update_params, only: [:update]

  protected

  def configure_sign_up_params
    devise_parameter_sanitizer.permit(:sign_up, keys: [:name])
  end

  def configure_account_update_params
    devise_parameter_sanitizer.permit(:account_update, keys: [:name])
  end
  
  def after_sign_up_path_for(resource)
    # Check if user signed up with intention to get free plan
    if params[:plan] == 'free' || session[:intended_plan] == 'free'
      # Activate free plan automatically
      resource.activate_free_plan!
      
      # Clear session
      session.delete(:intended_plan)
      
      # Redirect to dashboard with welcome message
      dashboard_path
    else
      # Normal signup flow - redirect to pricing
      pricing_path
    end
  end
  
  def after_sign_in_path_for(resource)
    # Check if user needs subscription selection
    if resource.needs_subscription_selection?
      pricing_path
    else
      dashboard_path
    end
  end
end 