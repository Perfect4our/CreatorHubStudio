class Subscription < ApplicationRecord
  include DashboardOptimization
  
  belongs_to :user
  has_many :youtube_videos, dependent: :destroy
  has_many :analytics_snapshots, dependent: :destroy
  has_many :daily_stats, dependent: :destroy
  # Removed: daily_view_trackings (consolidated into youtube_daily_metrics)
  # Removed: youtube_analytics_data (consolidated into youtube_daily_metrics)
  has_many :youtube_comprehensive_analytics, dependent: :destroy
  has_many :youtube_daily_metrics, dependent: :destroy
  has_many :youtube_channel_snapshots, dependent: :destroy
  
  validates :auth_token, presence: true
  validates :platform, presence: true
  validates :channel_id, presence: true, uniqueness: { scope: [:user_id, :platform] }
  
  # REMOVED: Multi-channel support now allows multiple active YouTube subscriptions per user
  # This enables users to connect multiple YouTube channels from different Google accounts
  # or multiple channels from the same Google account for comprehensive analytics
  
  scope :active, -> { where(active: true) }
  scope :by_platform, ->(platform) { where(platform: platform) }
  
  before_validation :set_channel_id_if_missing
  before_create :ensure_initial_sync_needed
  
  def display_name
    account_name.presence || account_username.presence || "#{platform.capitalize} Account"
  end
  
  def token_expired?
    expires_at.present? && expires_at < Time.current
  end
  
  def quota_high?
    # Check if we've made too many API calls recently
    # This is a simple implementation - in production you'd track actual API usage
    false # For now, always return false to allow processing
  end
  
  # Connection status tracking for improved UX
  def connection_healthy?
    active? && !token_expired? && (token_refresh_failures || 0) < 3
  end
  
  def connection_status
    return 'inactive' unless active?
    return 'expired' if token_expired?
    return 'failing' if (token_refresh_failures || 0) >= 3
    return 'healthy'
  end
  
  def connection_status_message
    case connection_status
    when 'inactive'
      'Account disconnected'
    when 'token_expired'
      'Authorization expired - please reconnect'
    when 'failing'
      'Connection issues - please reconnect'
    when 'healthy'
      'Connected and syncing'
    else
      'Unknown status'
    end
  end
  
  def mark_connection_failure!(error_message = nil)
    increment!(:token_refresh_failures)
    update_column(:last_error_message, error_message) if error_message.present?
    Rails.logger.warn "[Subscription::#{id}] Connection failure ##{token_refresh_failures}: #{error_message}"
  end
  
  def reset_connection_failures!
    update_columns(
      token_refresh_failures: 0,
      last_error_message: nil,
      updated_at: Time.current
    )
    Rails.logger.info "[Subscription::#{id}] Connection failures reset - healthy again"
  end
  
  def refresh_access_token!
    # Mock implementation - in production this would call the API
    # to refresh the token using the refresh_token
    update(
      auth_token: "new_mock_token_#{Time.now.to_i}",
      refresh_token: "new_mock_refresh_token_#{Time.now.to_i}",
      expires_at: 30.days.from_now
    )
  end
  
  def fetch_profile_data
    # Mock implementation - in production this would call the platform API
    {
      display_name: display_name,
      avatar_url: "https://placehold.co/200x200?text=#{platform}",
      follower_count: rand(1000..100000),
      following_count: rand(100..1000),
      video_count: rand(10..200),
      total_likes: rand(10000..1000000)
    }
  end
  
  def fetch_videos
    # Mock implementation - in production this would call the platform API
    10.times.map do |i|
      {
        video_id: "video_#{i}_#{Time.now.to_i}",
        title: "#{platform.capitalize} Video ##{i}",
        view_count: rand(1000..100000),
        like_count: rand(100..10000),
        comment_count: rand(10..1000),
        share_count: rand(5..500),
        created_at_tiktok: rand(1..365).days.ago,
        thumbnail_url: "https://placehold.co/320x180?text=#{platform}+#{i}"
      }
    end
  end
  
  def create_daily_snapshot
    profile_data = fetch_profile_data
    videos = [] # TikTok videos removed, keeping structure for other platforms
    
    analytics_snapshots.create!(
      follower_count: profile_data[:follower_count],
      total_views: videos.sum(:view_count),
      total_likes: videos.sum(:like_count),
      revenue_cents: calculate_estimated_revenue(videos.sum(:view_count)),
      snapshot_date: Date.current
    )
  end
  
  def service_class
    case platform&.downcase
    when 'youtube'
      YoutubeService
    when 'instagram'
      InstagramService
    when 'twitter'
      TwitterService
    when 'twitch'
      TwitchService
    when 'linkedin'
      LinkedinService
    when 'facebook'
      FacebookService
    else
      # TikTok support removed
      nil
    end
  end
  
  def sync_stats!
    service = service_class&.new(self)
    service&.sync!
  end
  
  # Track daily views using public data - now uses youtube_daily_metrics
  def track_daily_views!
    service = service_class&.new(self)
    return unless service
    
    today = Date.current
    existing_metric = youtube_daily_metrics.find_by(analytics_date: today)
    
    # Get current public stats
    current_stats = service.get_public_stats
    
    if existing_metric
      # Update existing record with current stats
      previous_views = existing_metric.views || 0
      previous_subscribers = existing_metric.subscribers || 0
      
      existing_metric.update!(
        views: (current_stats[:total_views] || 0) - previous_views, # Daily gain
        subscribers: (current_stats[:total_subscribers] || 0) - previous_subscribers, # Daily gain
        revenue: calculate_estimated_revenue_decimal(current_stats[:total_views] || 0),
        api_status: 'estimated',
        source: 'public_api'
      )
    else
      # Create new metric record
      # Try to get yesterday's data to calculate gains
      yesterday_metric = youtube_daily_metrics.find_by(analytics_date: today - 1.day)
      previous_views = yesterday_metric&.views || 0
      previous_subscribers = yesterday_metric&.subscribers || 0
      
      youtube_daily_metrics.create!(
        user_id: user.id,
        analytics_date: today,
        views: (current_stats[:total_views] || 0) - previous_views, # Daily gain
        subscribers: (current_stats[:total_subscribers] || 0) - previous_subscribers, # Daily gain
        revenue: calculate_estimated_revenue_decimal(current_stats[:total_views] || 0),
        watch_time_hours: ((current_stats[:total_views] || 0) * 4.0 / 60.0), # Estimate
        api_status: 'estimated',
        source: 'public_api'
      )
    end
  end
  
  def youtube?
    platform == 'youtube'
  end

  # Get the most recent YouTube channel snapshot for this subscription
  # Returns: YoutubeChannelSnapshot or nil
  #
  # Example:
  #   subscription.latest_snapshot
  #   # => #<YoutubeChannelSnapshot cumulative_views: 1234567>
  def latest_snapshot
    youtube_channel_snapshots.recent.first
  end

  def valid_youtube_credentials?
    platform == 'youtube' && auth_token.present? && channel_id.present?
  end

  def google_account_token
    return nil unless platform == 'youtube' && auth_token.present?
    
    Signet::OAuth2::Client.new(
      access_token: auth_token,
      refresh_token: refresh_token,
      expires_at: expires_at
    )
  end

  # Check if YouTube analytics scope is missing
  def missing_youtube_analytics_scope?
    return false unless platform == 'youtube'
    
    # If scope is completely empty or nil, assume we have sufficient access for existing connections
    # This prevents unnecessary re-auth for users who successfully connected before
    return false if scope.blank?
    
    # Only require re-auth if scope is explicitly limited and missing critical permissions
    has_youtube_readonly = scope.to_s.include?('youtube.readonly') || scope.to_s.include?('https://www.googleapis.com/auth/youtube.readonly')
    has_analytics_readonly = scope.to_s.include?('yt-analytics.readonly') || scope.to_s.include?('https://www.googleapis.com/auth/yt-analytics.readonly')
    
    # Be more lenient - if we have basic YouTube access and the user is already connected, don't force re-auth
    if has_youtube_readonly && auth_token.present?
      Rails.logger.info "[YouTube::Scope] User has basic YouTube access - allowing connection (analytics: #{has_analytics_readonly})"
      return false
    end
    
    # Only force re-auth if we clearly don't have basic YouTube access
    !has_youtube_readonly
  end

  # Mark that initial background jobs have been enqueued for this subscription
  def mark_initial_jobs_enqueued!
    update!(initial_jobs_enqueued: true, last_synced_at: Time.current)
  end

  # Check if initial jobs need to be enqueued
  def needs_initial_jobs?
    !initial_jobs_enqueued?
  end

  # Initial sync status management
  def needs_initial_sync?
    initial_sync_needed?
  end

  def mark_initial_sync_completed!
    Rails.logger.info "[InitialSync] ✅ Marking initial sync completed for subscription #{id} (#{display_name})"
    update!(
      initial_sync_needed: false,
      last_synced_at: Time.current
    )
  end

  def force_initial_sync!
    Rails.logger.info "[InitialSync] 🔄 Forcing initial sync for subscription #{id} (#{display_name})"
    update!(
      initial_sync_needed: true,
      last_synced_at: nil
    )
  end

  # Check if subscription is in a state where dashboard should show loading
  def dashboard_should_show_loading?
    initial_sync_needed? && active?
  end

  # Data version management for versioned caching system
  def bump_data_version!
    Rails.logger.info "[DataVersion] 🔄 Bumping data version for subscription #{id} (#{display_name})"
    increment!(:data_version)
    Rails.logger.info "[DataVersion] ✅ Data version bumped to #{data_version} for subscription #{id}"

    # Clear any existing cache for this subscription
    ReadyCache.clear_user_cache(user_id)

    data_version
  end

  # Check if subscription needs cache invalidation due to version changes
  def data_invalid?(cached_version)
    data_version != cached_version
  end

  private
  
  # PRODUCTION FIX: Ensure new subscriptions always need initial sync
  def ensure_initial_sync_needed
    self.initial_sync_needed = true if initial_sync_needed.nil?
    Rails.logger.info "[Subscription] 🆕 New subscription will require initial sync: #{display_name}"
  end
  
  def calculate_estimated_revenue(views)
    # Mock implementation - this is a simplified calculation
    # In reality, revenue depends on many factors
    (views * rand(0.001..0.005) * 100).to_i # Convert to cents
  end
  
  def calculate_estimated_revenue_decimal(views)
    # Calculate revenue as decimal for the new tracking system
    views * rand(0.001..0.005)
  end
  
  def set_channel_id_if_missing
    if channel_id.blank?
      # Generate a channel_id based on platform-specific identifier
      case platform&.downcase
      when 'youtube'
        self.channel_id = channel_id.presence || "yt_#{SecureRandom.hex(8)}"
      else
        self.channel_id = channel_id.presence || "#{platform}_#{SecureRandom.hex(8)}"
      end
    end
  end
end
