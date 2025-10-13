class FeedbackController < ApplicationController
  before_action :authenticate_user!
  
  def create
    feedback_type = params[:type]
    
    case feedback_type
    when 'feature_request'
      handle_feature_request
    when 'bug_report'
      handle_bug_report
    when 'general_feedback'
      handle_general_feedback
    else
      render json: { error: 'Invalid feedback type' }, status: :bad_request
    end
  rescue => e
    Rails.logger.error "Feedback submission error: #{e.message}"
    render json: { error: 'Failed to submit feedback' }, status: :internal_server_error
  end
  
  private
  
  def handle_feature_request
    title = params[:title]&.strip
    description = params[:description]&.strip
    priority = params[:priority] || 'medium'
    
    return render json: { error: 'Title and description are required' }, status: :bad_request if title.blank? || description.blank?
    
    # Create feedback record
    feedback = Feedback.create!(
      user: current_user,
      feedback_type: 'feature_request',
      title: title,
      content: {
        description: description,
        priority: priority
      },
      status: 'submitted'
    )
    
    # Send notification email to admin (only in production)
    AdminMailer.feature_request_submitted(feedback).deliver_later if Rails.env.production?
    
    render json: { success: true, message: 'Feature request submitted successfully' }
  end
  
  def handle_bug_report
    title = params[:title]&.strip
    description = params[:description]&.strip
    expected = params[:expected]&.strip
    
    return render json: { error: 'All fields are required' }, status: :bad_request if title.blank? || description.blank? || expected.blank?
    
    feedback_content = {
      description: description,
      expected_behavior: expected,
      browser: request.user_agent,
      timestamp: Time.current
    }
    
    # Handle screenshot upload
    if params[:screenshot].present?
      begin
        screenshot = upload_screenshot(params[:screenshot])
        feedback_content[:screenshot_url] = screenshot
      rescue => e
        Rails.logger.error "Screenshot upload failed: #{e.message}"
        # Continue without screenshot
      end
    end
    
    # Create feedback record
    feedback = Feedback.create!(
      user: current_user,
      feedback_type: 'bug_report',
      title: title,
      content: feedback_content,
      status: 'submitted'
    )
    
    # Send notification email to admin (only in production)
    AdminMailer.bug_report_submitted(feedback).deliver_later if Rails.env.production?
    
    render json: { success: true, message: 'Bug report submitted successfully' }
  end
  
  def handle_general_feedback
    subject = params[:subject]&.strip
    message = params[:message]&.strip
    rating = params[:rating]
    
    return render json: { error: 'Subject and message are required' }, status: :bad_request if subject.blank? || message.blank?
    
    feedback_content = {
      message: message,
      rating: rating,
      timestamp: Time.current
    }
    
    # Create feedback record
    feedback = Feedback.create!(
      user: current_user,
      feedback_type: 'general_feedback',
      title: subject,
      content: feedback_content,
      status: 'submitted'
    )
    
    # Send notification email to admin (only in production)
    AdminMailer.general_feedback_submitted(feedback).deliver_later if Rails.env.production?
    
    render json: { success: true, message: 'Feedback submitted successfully' }
  end
  
  def upload_screenshot(screenshot_file)
    # Validate file type
    unless screenshot_file.content_type.start_with?('image/')
      raise "Invalid file type: #{screenshot_file.content_type}"
    end
    
    # Validate file size (max 10MB)
    max_size = 10.megabytes
    if screenshot_file.size > max_size
      raise "File too large: #{screenshot_file.size} bytes (max: #{max_size} bytes)"
    end
    
    # Generate unique filename
    extension = File.extname(screenshot_file.original_filename)
    filename = "feedback_screenshot_#{current_user.id}_#{Time.current.to_i}#{extension}"
    
    # Store in temporary location for now
    # In production, you'd want to use cloud storage like AWS S3
    upload_path = Rails.root.join('tmp', 'feedback_screenshots')
    FileUtils.mkdir_p(upload_path)
    
    full_path = upload_path.join(filename)
    File.open(full_path, 'wb') do |file|
      file.write(screenshot_file.read)
    end
    
    # Return relative path for storage
    "/tmp/feedback_screenshots/#{filename}"
  end
end
