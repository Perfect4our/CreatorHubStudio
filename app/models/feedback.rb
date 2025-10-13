class Feedback < ApplicationRecord
  belongs_to :user
  
  validates :feedback_type, presence: true, inclusion: { in: %w[feature_request bug_report general_feedback] }
  validates :title, presence: true, length: { maximum: 255 }
  validates :status, presence: true, inclusion: { in: %w[submitted in_review completed rejected] }
  validates :content, presence: true
  
  serialize :content, type: Hash, coder: JSON
  
  scope :recent, -> { order(created_at: :desc) }
  scope :by_type, ->(type) { where(feedback_type: type) }
  scope :pending, -> { where(status: ['submitted', 'in_review']) }
  
  def priority
    content['priority'] if feedback_type == 'feature_request'
  end
  
  def rating
    content['rating'] if feedback_type == 'general_feedback'
  end
  
  def screenshot_url
    content['screenshot_url'] if feedback_type == 'bug_report'
  end
  
  def description
    content['description'] || content['message']
  end
end
