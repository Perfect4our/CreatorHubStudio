# Model for tracking manual edits to subscriber counts
# Provides audit trail for all subscriber count changes made by users
class SubscriberEditLog < ApplicationRecord
  belongs_to :subscription
  belongs_to :user
  
  validates :old_count, :new_count, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :reason, presence: true
  
  # Common reasons for edits
  REASONS = {
    manual_edit: 'Manual Edit',
    api_correction: 'API Correction',
    system_adjustment: 'System Adjustment'
  }.freeze
  
  # Scope to get recent edits
  scope :recent, -> { order(created_at: :desc).limit(50) }
  scope :for_user, ->(user_id) { where(user_id: user_id) }
  scope :for_subscription, ->(subscription_id) { where(subscription_id: subscription_id) }
  
  # Calculate the change (delta)
  def delta
    new_count - old_count
  end
  
  # Human-readable delta
  def delta_display
    delta_value = delta
    if delta_value > 0
      "+#{delta_value}"
    elsif delta_value < 0
      delta_value.to_s
    else
      "0"
    end
  end
end

