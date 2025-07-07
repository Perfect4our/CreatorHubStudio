class YoutubeAnalyticsData < ApplicationRecord
  belongs_to :subscription

  # Validations
  validates :channel_id, presence: true
  validates :date, presence: true, uniqueness: { scope: :subscription_id }
  validates :views, :subscribers_gained, :subscribers_lost, 
            :estimated_minutes_watched, numericality: { greater_than_or_equal_to: 0, allow_nil: true }
  validates :net_subscribers, numericality: { allow_nil: true } # Can be negative
  validates :estimated_revenue, :ad_revenue, :red_revenue, 
            numericality: { greater_than_or_equal_to: 0, allow_nil: true }

  # Scopes
  scope :recent, -> { order(date: :desc) }
  scope :for_date_range, ->(start_date, end_date) { where(date: start_date..end_date) }
  scope :for_channel, ->(channel_id) { where(channel_id: channel_id) }
  
  # Calculate cumulative totals for chart display
  scope :with_cumulative_views, -> {
    select('*, SUM(views) OVER (ORDER BY date ROWS UNBOUNDED PRECEDING) as cumulative_views')
  }

  # Class methods for data retrieval
  def self.get_chart_data(subscription, start_date, end_date)
    analytics_data = where(subscription: subscription)
                    .for_date_range(start_date, end_date)
                    .order(:date)

    return nil if analytics_data.empty?

    {
      dates: analytics_data.pluck(:date).map(&:strftime).map { |d| d.strftime('%Y-%m-%d') },
      views: analytics_data.pluck(:views),
      subscribers: analytics_data.pluck(:net_subscribers),
      revenue: analytics_data.pluck(:estimated_revenue),
      watch_time: analytics_data.pluck(:estimated_minutes_watched),
      has_data: analytics_data.any?
    }
  end

  def self.latest_data_for_subscription(subscription)
    where(subscription: subscription).recent.first
  end

  def self.data_available_for_range?(subscription, start_date, end_date)
    expected_days = (end_date - start_date).to_i + 1
    actual_days = where(subscription: subscription)
                 .for_date_range(start_date, end_date)
                 .count
    
    # Consider data available if we have at least 70% of expected days
    # (accounts for weekends, holidays when YouTube might not have data)
    actual_days >= (expected_days * 0.7).ceil
  end

  # Instance methods
  def raw_data
    JSON.parse(raw_analytics_data) if raw_analytics_data.present?
  rescue JSON::ParserError
    {}
  end

  def raw_data=(data)
    self.raw_analytics_data = data.to_json if data
  end

  def to_chart_point
    {
      date: date.strftime('%Y-%m-%d'),
      views: views,
      subscribers: net_subscribers,
      revenue: estimated_revenue.to_f,
      watch_time: estimated_minutes_watched
    }
  end
end 