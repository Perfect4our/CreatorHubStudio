# YoutubeChannelSnapshot Model
#
# Purpose: Stores point-in-time snapshots of cumulative YouTube channel statistics
# from the YouTube Data API v3. These snapshots are used to:
# - Calculate daily view/subscriber growth by comparing consecutive snapshots
# - Provide historical trend data for analytics
# - Support estimation when Analytics API data is delayed (2-day YouTube delay)
#
# Key Concepts:
# - Stores CUMULATIVE totals (not daily deltas)
# - Daily growth = today.cumulative_views - yesterday.cumulative_views
# - Multiple snapshots per day allowed (datetime precision)
# - Cascading deletes when user/subscription removed
#
# Usage Example:
#   # Create a snapshot
#   snapshot = YoutubeChannelSnapshot.create!(
#     user: current_user,
#     subscription: youtube_subscription,
#     channel_id: 'UCxxxxx',
#     cumulative_views: 1_234_567,
#     cumulative_subscribers: 12_345,
#     video_count: 123,
#     snapshot_at: Time.current,
#     source: 'data_api'
#   )
#
#   # Calculate growth
#   previous = YoutubeChannelSnapshot.for_subscription(sub.id)
#                                    .where('snapshot_at < ?', snapshot.snapshot_at)
#                                    .recent.first
#   growth = snapshot.calculate_daily_growth_from(previous)
#   # => { views_gained: 1250, subscribers_gained: 12, videos_added: 1, days_between: 1.0 }
#
class YoutubeChannelSnapshot < ApplicationRecord
  # ============================================================================
  # ASSOCIATIONS
  # ============================================================================
  
  belongs_to :user
  belongs_to :subscription
  
  # ============================================================================
  # VALIDATIONS
  # ============================================================================
  
  validates :user, presence: true
  validates :subscription, presence: true
  validates :channel_id, presence: true
  validates :cumulative_views, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :snapshot_at, presence: true
  
  # Optional: Validate that cumulative values are non-negative when present
  validates :cumulative_subscribers, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :video_count, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  
  # Optional: Validate source is one of expected values
  validates :source, inclusion: { in: %w[data_api analytics_api], allow_blank: true }
  
  # ============================================================================
  # SCOPES
  # ============================================================================
  
  # Order snapshots by most recent first
  # Usage: YoutubeChannelSnapshot.recent
  scope :recent, -> { order(snapshot_at: :desc) }
  
  # Get snapshots for a specific subscription
  # Usage: YoutubeChannelSnapshot.for_subscription(123)
  scope :for_subscription, ->(subscription_id) { where(subscription_id: subscription_id) }
  
  # Get snapshots within a date range (inclusive)
  # Usage: YoutubeChannelSnapshot.for_date_range(7.days.ago, Date.current)
  scope :for_date_range, ->(start_date, end_date) {
    where(snapshot_at: start_date.beginning_of_day..end_date.end_of_day)
  }
  
  # Get snapshots from the public Data API (not Analytics API)
  # Usage: YoutubeChannelSnapshot.from_data_api
  scope :from_data_api, -> { where(source: 'data_api') }
  
  # Get snapshots from a specific channel ID
  # Usage: YoutubeChannelSnapshot.for_channel('UCxxxxx')
  scope :for_channel, ->(channel_id) { where(channel_id: channel_id) }
  
  # ============================================================================
  # CLASS METHODS
  # ============================================================================
  
  # Get the most recent snapshot for a subscription
  # Returns: YoutubeChannelSnapshot or nil
  #
  # Example:
  #   latest = YoutubeChannelSnapshot.latest_for_subscription(123)
  #   puts "Latest views: #{latest.cumulative_views}"
  def self.latest_for_subscription(subscription_id)
    for_subscription(subscription_id).recent.first
  end
  
  # Get snapshots for a specific day (any time during that day)
  # Returns: ActiveRecord::Relation
  #
  # Example:
  #   today_snapshots = YoutubeChannelSnapshot.for_day(Date.current)
  def self.for_day(date)
    where(snapshot_at: date.beginning_of_day..date.end_of_day)
  end
  
  # Get the most recent snapshot before a specific time
  # Returns: YoutubeChannelSnapshot or nil
  #
  # Example:
  #   snapshot = YoutubeChannelSnapshot.latest_before(1.day.ago, subscription_id: 123)
  def self.latest_before(time, subscription_id: nil)
    scope = where('snapshot_at < ?', time).recent
    scope = scope.for_subscription(subscription_id) if subscription_id
    scope.first
  end
  
  # Get daily snapshots for a date range (one per day, most recent for each day)
  # Returns: Hash with Date keys and YoutubeChannelSnapshot values
  #
  # Example:
  #   daily = YoutubeChannelSnapshot.daily_snapshots_for_range(
  #     7.days.ago.to_date, 
  #     Date.current, 
  #     subscription_id: 123
  #   )
  #   # => { Date.current => #<YoutubeChannelSnapshot>, ... }
  def self.daily_snapshots_for_range(start_date, end_date, subscription_id:)
    snapshots = for_subscription(subscription_id)
                .for_date_range(start_date, end_date)
                .order(snapshot_at: :desc)
    
    # Group by date and take the most recent snapshot for each day
    snapshots_by_date = {}
    snapshots.each do |snapshot|
      date = snapshot.snapshot_at.to_date
      snapshots_by_date[date] ||= snapshot
    end
    
    snapshots_by_date
  end
  
  # ============================================================================
  # INSTANCE METHODS
  # ============================================================================
  
  # Calculate daily growth metrics compared to a previous snapshot
  # Returns: Hash with growth metrics
  #
  # Args:
  #   previous_snapshot (YoutubeChannelSnapshot): Earlier snapshot to compare against
  #
  # Returns:
  #   {
  #     views_gained: Integer (can be negative if views decreased),
  #     subscribers_gained: Integer or nil (can be negative),
  #     videos_added: Integer or nil (can be negative),
  #     days_between: Float (decimal days between snapshots),
  #     daily_view_rate: Float (views per day),
  #     valid: Boolean (true if comparison is valid)
  #   }
  #
  # Example:
  #   today = YoutubeChannelSnapshot.latest_for_subscription(123)
  #   yesterday = YoutubeChannelSnapshot.latest_before(1.day.ago, subscription_id: 123)
  #   growth = today.calculate_daily_growth_from(yesterday)
  #   
  #   if growth[:valid]
  #     puts "Views gained: #{growth[:views_gained]}"
  #     puts "Subscribers gained: #{growth[:subscribers_gained]}"
  #     puts "Daily view rate: #{growth[:daily_view_rate]} views/day"
  #   end
  def calculate_daily_growth_from(previous_snapshot)
    # Handle nil or invalid previous snapshot
    unless previous_snapshot.is_a?(YoutubeChannelSnapshot)
      return {
        views_gained: nil,
        subscribers_gained: nil,
        videos_added: nil,
        days_between: nil,
        daily_view_rate: nil,
        valid: false,
        error: 'Invalid previous snapshot'
      }
    end
    
    # Ensure previous snapshot is actually earlier
    if previous_snapshot.snapshot_at >= snapshot_at
      return {
        views_gained: nil,
        subscribers_gained: nil,
        videos_added: nil,
        days_between: nil,
        daily_view_rate: nil,
        valid: false,
        error: 'Previous snapshot must be earlier than current snapshot'
      }
    end
    
    # Calculate time difference in days (with decimal precision)
    days_between = (snapshot_at - previous_snapshot.snapshot_at) / 1.day
    
    # Calculate view growth
    views_gained = cumulative_views - previous_snapshot.cumulative_views
    
    # Calculate subscriber growth (handle nil values)
    subscribers_gained = if cumulative_subscribers && previous_snapshot.cumulative_subscribers
                          cumulative_subscribers - previous_snapshot.cumulative_subscribers
                        else
                          nil
                        end
    
    # Calculate video count change (handle nil values)
    videos_added = if video_count && previous_snapshot.video_count
                    video_count - previous_snapshot.video_count
                  else
                    nil
                  end
    
    # Calculate daily view rate (views per day)
    daily_view_rate = if days_between > 0
                       (views_gained.to_f / days_between).round(2)
                     else
                       0.0
                     end
    
    {
      views_gained: views_gained,
      subscribers_gained: subscribers_gained,
      videos_added: videos_added,
      days_between: days_between.round(2),
      daily_view_rate: daily_view_rate,
      valid: true
    }
  end
  
  # Check if this snapshot is fresh (taken recently)
  # Returns: Boolean
  #
  # Args:
  #   threshold (ActiveSupport::Duration): How old before considered stale (default: 6 hours)
  #
  # Example:
  #   snapshot.fresh? # => true if taken in last 6 hours
  #   snapshot.fresh?(threshold: 1.hour) # => true if taken in last hour
  def fresh?(threshold: 6.hours)
    snapshot_at > threshold.ago
  end
  
  # Get a human-readable summary of this snapshot
  # Returns: String
  #
  # Example:
  #   snapshot.summary
  #   # => "1,234,567 views | 12,345 subscribers | 123 videos (captured 2 hours ago)"
  def summary
    parts = ["#{cumulative_views.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse} views"]
    parts << "#{cumulative_subscribers.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse} subscribers" if cumulative_subscribers
    parts << "#{video_count} videos" if video_count
    
    time_ago = Time.current - snapshot_at
    time_ago_text = if time_ago < 1.hour
                     "#{(time_ago / 60).round} minutes ago"
                   elsif time_ago < 1.day
                     "#{(time_ago / 1.hour).round} hours ago"
                   else
                     "#{(time_ago / 1.day).round} days ago"
                   end
    
    "#{parts.join(' | ')} (captured #{time_ago_text})"
  end
  
  # Check if this snapshot belongs to the same channel as another
  # Returns: Boolean
  #
  # Example:
  #   snapshot1.same_channel_as?(snapshot2) # => true/false
  def same_channel_as?(other_snapshot)
    return false unless other_snapshot.is_a?(YoutubeChannelSnapshot)
    channel_id == other_snapshot.channel_id
  end
end

