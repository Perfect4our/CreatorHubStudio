class AdminMailer < ApplicationMailer
  default from: Rails.application.credentials.dig(:email, :from) || "noreply@creativehub.studio"
  
  def feature_request_submitted(feedback)
    @feedback = feedback
    @user = feedback.user
    @priority = feedback.content['priority']
    @description = feedback.content['description']
    
    mail(
      to: admin_email,
      subject: "🚀 New Feature Request: #{feedback.title}",
      template_name: 'feature_request_submitted'
    )
  end
  
  def bug_report_submitted(feedback)
    @feedback = feedback
    @user = feedback.user
    @description = feedback.content['description']
    @expected_behavior = feedback.content['expected_behavior']
    @browser = feedback.content['browser']
    @screenshot_url = feedback.content['screenshot_url']
    
    mail(
      to: admin_email,
      subject: "🐛 New Bug Report: #{feedback.title}",
      template_name: 'bug_report_submitted'
    )
  end
  
  def general_feedback_submitted(feedback)
    @feedback = feedback
    @user = feedback.user
    @message = feedback.content['message']
    @rating = feedback.content['rating']
    
    mail(
      to: admin_email,
      subject: "💬 New Feedback: #{feedback.title}",
      template_name: 'general_feedback_submitted'
    )
  end
  
  private
  
  def admin_email
    # You can set this in your credentials or environment variables
    Rails.application.credentials.dig(:admin_email) || 
    ENV['ADMIN_EMAIL'] || 
    "admin@creativehub.studio"
  end
end
