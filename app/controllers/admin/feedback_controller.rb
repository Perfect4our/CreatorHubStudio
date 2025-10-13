class Admin::FeedbackController < ApplicationController
  before_action :authenticate_user!
  before_action :ensure_admin
  
  def index
    @feedback_items = Feedback.includes(:user)
                              .order(created_at: :desc)
                              .limit(50)
    
    # Filter by type if specified
    if params[:type].present? && ['feature_request', 'bug_report', 'general_feedback'].include?(params[:type])
      @feedback_items = @feedback_items.where(feedback_type: params[:type])
    end
    
    # Filter by status if specified
    if params[:status].present? && ['submitted', 'in_review', 'completed', 'rejected'].include?(params[:status])
      @feedback_items = @feedback_items.where(status: params[:status])
    end
    
    @stats = {
      total: Feedback.count,
      pending: Feedback.where(status: 'submitted').count,
      feature_requests: Feedback.where(feedback_type: 'feature_request').count,
      bug_reports: Feedback.where(feedback_type: 'bug_report').count,
      general_feedback: Feedback.where(feedback_type: 'general_feedback').count
    }
  end
  
  def show
    @feedback = Feedback.find(params[:id])
  end
  
  def update_status
    @feedback = Feedback.find(params[:id])
    
    if @feedback.update(status: params[:status], admin_notes: params[:admin_notes])
      redirect_to admin_feedback_index_path, notice: 'Feedback status updated successfully'
    else
      redirect_to admin_feedback_index_path, alert: 'Failed to update status'
    end
  end
  
  def mark_complete
    @feedback = Feedback.find(params[:id])
    
    if @feedback.update(status: 'completed')
      render json: { success: true, message: 'Feedback marked as completed' }
    else
      render json: { success: false, message: 'Failed to update status' }
    end
  end
  
  def delete_feedback
    @feedback = Feedback.find(params[:id])
    
    if @feedback.destroy
      render json: { success: true, message: 'Feedback deleted successfully' }
    else
      render json: { success: false, message: 'Failed to delete feedback' }
    end
  end
  
  private
  
  def ensure_admin
    # For development/testing, allow all authenticated users
    return true if Rails.env.development?
    
    # Production admin check using User#admin? method
    unless current_user.admin?
      redirect_to root_path, alert: 'Access denied. Admin privileges required.'
      return false
    end
    
    true
  end
end
