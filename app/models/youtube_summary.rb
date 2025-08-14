class YoutubeSummary < ApplicationRecord
  belongs_to :user
  
  validates :user_id, presence: true
  validates :fetched_at, presence: true
  
  scope :recent, -> { order(fetched_at: :desc) }
  scope :for_user, ->(user) { where(user: user) }
  
  # Get the latest summary for a user
  def self.latest_for_user(user)
    where(user: user).order(fetched_at: :desc).first
  end
  
  # Check if this summary is recent (within last hour)
  def recent?
    fetched_at && fetched_at > 1.hour.ago
  end
  
  # Format deltas with proper signs
  def formatted_views_delta
    return "0%" if views_delta.nil?
    sign = views_delta >= 0 ? "+" : ""
    "#{sign}#{views_delta.round(1)}%"
  end
  
  def formatted_subscribers_delta
    return "0%" if subscribers_delta.nil?
    sign = subscribers_delta >= 0 ? "+" : ""
    "#{sign}#{subscribers_delta.round(1)}%"
  end
  
  def formatted_revenue_delta
    return "0%" if revenue_delta.nil?
    sign = revenue_delta >= 0 ? "+" : ""
    "#{sign}#{revenue_delta.round(1)}%"
  end
  
  def formatted_watch_time_delta
    return "0%" if watch_time_delta.nil?
    sign = watch_time_delta >= 0 ? "+" : ""
    "#{sign}#{watch_time_delta.round(1)}%"
  end
end
