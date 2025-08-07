class ShareLink < ApplicationRecord
  belongs_to :user
  
  validates :token, presence: true, uniqueness: true
  validates :expires_at, presence: true
  
  before_validation :generate_token, on: :create
  
  scope :active, -> { where('expires_at > ?', Time.current) }
  scope :expired, -> { where('expires_at <= ?', Time.current) }
  
  def expired?
    expires_at <= Time.current
  end
  
  def active?
    !expired?
  end
  
  def expires_in_hours
    return 0 if expired?
    ((expires_at - Time.current) / 1.hour).round(1)
  end
  
  def self.create_for_dashboard(user, period: 'last_28', platform: nil, expires_in: 24.hours)
    # Clean up old expired links for this user
    user.share_links.expired.delete_all
    
    # Generate dashboard data snapshot
    subscriptions = user.subscriptions.active
    subscriptions = subscriptions.where(platform: platform) if platform.present?
    
    start_date, end_date = get_date_range_for_period(period)
    
    dashboard_data = {
      period: period,
      platform: platform,
      date_range: { start: start_date, end: end_date },
      user_email: user.email,
      generated_at: Time.current.iso8601
    }
    
    # Only include actual data if user has subscriptions and data
    if subscriptions.any?
      # Calculate KPIs (simplified version to avoid complex calculations)
      total_views = 0
      total_subscribers = 0
      total_revenue = 0
      
      subscriptions.each do |subscription|
        # Get latest tracking data for basic stats
        latest_tracking = subscription.daily_view_trackings.recent.first
        if latest_tracking
          total_views += latest_tracking.total_views || 0
          total_subscribers += latest_tracking.total_subscribers || 0
          total_revenue += latest_tracking.estimated_revenue&.to_f || 0
        end
      end
      
      dashboard_data[:kpis] = {
        views: total_views,
        subscribers: total_subscribers,
        revenue: total_revenue.round(2)
      }
      
      dashboard_data[:accounts] = subscriptions.map do |sub|
        {
          platform: sub.platform,
          account_name: sub.account_name || sub.platform_user_id,
          connected_at: sub.created_at.iso8601
        }
      end
    else
      dashboard_data[:kpis] = { views: 0, subscribers: 0, revenue: 0 }
      dashboard_data[:accounts] = []
    end
    
    share_link = create!(
      user: user,
      expires_at: expires_in.from_now,
      dashboard_data: dashboard_data
    )
    
    Rails.logger.info "[ShareLink Model] Created share link #{share_link.id} for user #{user.id}"
    share_link
  end
  
  private
  
  def generate_token
    self.token = SecureRandom.urlsafe_base64(32)
  end
  
  def self.get_date_range_for_period(period)
    case period
    when 'last_7'
      [7.days.ago.to_date, 1.day.ago.to_date]
    when 'last_90' 
      [90.days.ago.to_date, 1.day.ago.to_date]
    when 'last_365'
      [365.days.ago.to_date, 1.day.ago.to_date]
    else # last_28 or default
      [28.days.ago.to_date, 1.day.ago.to_date]
    end
  end
end
