class SettingsController < ApplicationController
  before_action :authenticate_user!
  
  def index
    @subscriptions = current_user.subscriptions.active.order(:platform)
  end

  def update_realtime
    subscription = current_user.subscriptions.active.find_by(id: params[:subscription_id])
    
    if subscription
      subscription.update(enable_realtime: params[:enable_realtime])
      
      respond_to do |format|
        format.html { redirect_to settings_path, notice: "Real-time settings updated successfully." }
        format.json { render json: { success: true, subscription_id: subscription.id, enable_realtime: subscription.enable_realtime } }
      end
    else
      respond_to do |format|
        format.html { redirect_to settings_path, alert: "Subscription not found." }
        format.json { render json: { success: false, error: "Subscription not found." }, status: :not_found }
      end
    end
  end

  # Toggle demo mode for demo user only
  def toggle_demo_mode
    unless current_user.email == "creatorhub@demo.com"
      redirect_to settings_path, alert: "Not authorized" and return
    end

    # Handle case where demo_mode column doesn't exist yet
    unless current_user.respond_to?(:demo_mode) && current_user.has_attribute?(:demo_mode)
      redirect_to settings_path, alert: "Demo mode not available - database migration needed" and return
    end

    # Checkbox sends value "1" when checked, nil when unchecked
    current_user.update(demo_mode: params[:demo_mode].present?)
    flash[:notice] = "Demo mode is now #{current_user.demo_mode? ? 'enabled' : 'disabled'}."
    redirect_to settings_path

    # Demo mode toggle should NOT affect real user subscriptions
    # Only clean up demo-specific cache data if needed
    if !current_user.demo_mode?
      Rails.logger.info "🧹 Demo mode disabled for user ##{current_user.id} - real connections preserved"
      # Note: Real subscriptions are preserved and will be visible again
    else
      Rails.logger.info "🎭 Demo mode enabled for user ##{current_user.id} - real connections hidden but preserved"
    end
  end
end
