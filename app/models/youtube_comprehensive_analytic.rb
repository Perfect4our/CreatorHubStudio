class YoutubeComprehensiveAnalytic < ApplicationRecord
  belongs_to :user
  belongs_to :subscription
  
  validates :date, presence: true
  validates :user_id, presence: true
  validates :subscription_id, presence: true
  
  # Ensure one record per user/subscription/date combination
  validates :date, uniqueness: { scope: [:user_id, :subscription_id] }
  
  # Scopes for querying data
  scope :for_date_range, ->(start_date, end_date) { where(date: start_date..end_date) }
  scope :recent, ->(days = 28) { where('date >= ?', days.days.ago) }
  scope :for_user, ->(user) { where(user: user) }
  scope :for_subscription, ->(subscription) { where(subscription: subscription) }
  
  # Helper methods for data analysis
  def engagement_rate
    return 0 if views.nil? || views.zero?
    total_engagements = (likes || 0) + (comments || 0) + (shares || 0)
    (total_engagements.to_f / views * 100).round(2)
  end
  
  def watch_time_hours
    return 0 if estimated_minutes_watched.nil?
    (estimated_minutes_watched / 60.0).round(2)
  end
  
  def subscriber_net_change
    (subscribers_gained || 0) - (subscribers_lost || 0)
  end
  
  # Class methods for aggregated data
  def self.total_views_for_period(start_date, end_date)
    for_date_range(start_date, end_date).sum(:views)
  end
  
  def self.average_engagement_for_period(start_date, end_date)
    records = for_date_range(start_date, end_date).where.not(views: [nil, 0])
    return 0 if records.empty?
    
    total_views = records.sum(:views)
    total_engagements = records.sum('COALESCE(likes, 0) + COALESCE(comments, 0) + COALESCE(shares, 0)')
    
    return 0 if total_views.zero?
    (total_engagements.to_f / total_views * 100).round(2)
  end
end
