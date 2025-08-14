class YoutubeAnalyticsData < ApplicationRecord
  belongs_to :subscription
  
  validates :subscription_id, presence: true
  validates :date, presence: true
  validates :date, uniqueness: { scope: :subscription_id }
  
  scope :recent, -> { order(date: :desc) }
  scope :for_subscription, ->(subscription) { where(subscription: subscription) }
  scope :for_date_range, ->(start_date, end_date) { where(date: start_date..end_date) }
  
  # Get analytics data for a specific date range
  def self.in_date_range(start_date, end_date)
    where(date: start_date..end_date)
  end
  
  # Get the latest analytics data for a subscription
  def self.latest_for_subscription(subscription)
    where(subscription: subscription).order(date: :desc).first
  end
end
