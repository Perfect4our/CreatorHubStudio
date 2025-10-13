# YoutubeQuotaTracking Model
#
# Purpose: Track daily YouTube API quota usage to prevent exceeding limits
#
# YouTube API has a daily quota limit (default: 10,000 units for free tier).
# This model provides a simple way to track and monitor quota consumption
# across different API types.
#
# API Types:
# - 'data_api': YouTube Data API v3 (channels.list, videos.list, etc.)
#   - Typical costs: 1 unit per call
# - 'analytics_api': YouTube Analytics API (reports endpoint)
#   - Typical costs: 4-10 units per call depending on metrics
#
# Usage Examples:
#   # Increment quota usage
#   YoutubeQuotaTracking.increment_usage('data_api', 1)
#   YoutubeQuotaTracking.increment_usage('analytics_api', 10)
#
#   # Check current usage
#   used = YoutubeQuotaTracking.current_usage('data_api')
#   # => 245
#
#   # Check remaining quota
#   remaining = YoutubeQuotaTracking.quota_remaining('data_api')
#   # => 9755
#
#   # Check if we can make a request
#   if YoutubeQuotaTracking.quota_available?('data_api', 50)
#     # Safe to make API call
#   end
#
class YoutubeQuotaTracking < ApplicationRecord
  # Validations
  validates :date, presence: true
  validates :api_type, presence: true, inclusion: { in: %w[data_api analytics_api] }
  validates :quota_used, numericality: { greater_than_or_equal_to: 0 }
  validates :quota_limit, numericality: { greater_than: 0 }
  
  # Ensure unique date + api_type combination
  validates :api_type, uniqueness: { scope: :date }
  
  # Scopes
  scope :for_date, ->(date) { where(date: date) }
  scope :for_api_type, ->(api_type) { where(api_type: api_type) }
  scope :today, -> { where(date: Date.current) }
  
  # ============================================================================
  # CLASS METHODS
  # ============================================================================
  
  # Increment quota usage for a specific API type
  # Thread-safe using database-level increment
  #
  # Args:
  #   api_type (String): 'data_api' or 'analytics_api'
  #   amount (Integer): Quota units to add (default: 1)
  #   date (Date): Date to track (default: today)
  #
  # Returns:
  #   YoutubeQuotaTracking: Updated tracking record
  #
  # Example:
  #   YoutubeQuotaTracking.increment_usage('data_api', 1)
  #   YoutubeQuotaTracking.increment_usage('analytics_api', 10)
  def self.increment_usage(api_type, amount = 1, date = Date.current)
    return nil unless %w[data_api analytics_api].include?(api_type)
    return nil if amount <= 0
    
    # Find or create today's tracking record
    tracking = find_or_create_by!(date: date, api_type: api_type) do |record|
      record.quota_used = 0
      record.quota_limit = 10_000
    end
    
    # Atomically increment quota_used (thread-safe)
    tracking.increment!(:quota_used, amount)
    tracking.update_column(:last_updated_at, Time.current)
    
    # Log warning if approaching limit
    if tracking.quota_used >= tracking.quota_limit * 0.8
      percentage = (tracking.quota_used.to_f / tracking.quota_limit * 100).round(1)
      Rails.logger.warn "[YouTube::Quota] ⚠️ #{api_type} at #{percentage}% (#{tracking.quota_used}/#{tracking.quota_limit})"
    end
    
    tracking
  rescue ActiveRecord::RecordNotUnique
    # Race condition: retry once
    retry
  end
  
  # Get current quota usage for a specific API type
  #
  # Args:
  #   api_type (String): 'data_api' or 'analytics_api'
  #   date (Date): Date to check (default: today)
  #
  # Returns:
  #   Integer: Quota units used (0 if no record exists)
  #
  # Example:
  #   used = YoutubeQuotaTracking.current_usage('data_api')
  #   # => 245
  def self.current_usage(api_type, date = Date.current)
    tracking = find_by(date: date, api_type: api_type)
    tracking&.quota_used || 0
  end
  
  # Get remaining quota for a specific API type
  #
  # Args:
  #   api_type (String): 'data_api' or 'analytics_api'
  #   date (Date): Date to check (default: today)
  #
  # Returns:
  #   Integer: Quota units remaining
  #
  # Example:
  #   remaining = YoutubeQuotaTracking.quota_remaining('data_api')
  #   # => 9755
  def self.quota_remaining(api_type, date = Date.current)
    tracking = find_by(date: date, api_type: api_type)
    
    if tracking
      [tracking.quota_limit - tracking.quota_used, 0].max
    else
      10_000 # Default quota limit
    end
  end
  
  # Check if enough quota is available for a request
  #
  # Args:
  #   api_type (String): 'data_api' or 'analytics_api'
  #   required_quota (Integer): Quota units needed
  #   date (Date): Date to check (default: today)
  #
  # Returns:
  #   Boolean: true if enough quota available
  #
  # Example:
  #   if YoutubeQuotaTracking.quota_available?('analytics_api', 50)
  #     # Safe to make API call
  #   end
  def self.quota_available?(api_type, required_quota, date = Date.current)
    quota_remaining(api_type, date) >= required_quota
  end
  
  # Get quota usage percentage
  #
  # Args:
  #   api_type (String): 'data_api' or 'analytics_api'
  #   date (Date): Date to check (default: today)
  #
  # Returns:
  #   Float: Percentage of quota used (0.0 to 100.0)
  #
  # Example:
  #   percentage = YoutubeQuotaTracking.usage_percentage('data_api')
  #   # => 24.5
  def self.usage_percentage(api_type, date = Date.current)
    tracking = find_by(date: date, api_type: api_type)
    
    if tracking
      (tracking.quota_used.to_f / tracking.quota_limit * 100).round(2)
    else
      0.0
    end
  end
  
  # Get summary of all quota usage for a date
  #
  # Args:
  #   date (Date): Date to check (default: today)
  #
  # Returns:
  #   Hash: Summary of quota usage by API type
  #
  # Example:
  #   summary = YoutubeQuotaTracking.daily_summary
  #   # => {
  #   #   data_api: { used: 245, limit: 10000, remaining: 9755, percentage: 2.45 },
  #   #   analytics_api: { used: 120, limit: 10000, remaining: 9880, percentage: 1.2 },
  #   #   total: { used: 365, limit: 10000, remaining: 9635, percentage: 3.65 }
  #   # }
  def self.daily_summary(date = Date.current)
    trackings = for_date(date).index_by(&:api_type)
    
    summary = {}
    total_used = 0
    
    %w[data_api analytics_api].each do |api_type|
      tracking = trackings[api_type]
      
      if tracking
        summary[api_type.to_sym] = {
          used: tracking.quota_used,
          limit: tracking.quota_limit,
          remaining: [tracking.quota_limit - tracking.quota_used, 0].max,
          percentage: (tracking.quota_used.to_f / tracking.quota_limit * 100).round(2)
        }
        total_used += tracking.quota_used
      else
        summary[api_type.to_sym] = {
          used: 0,
          limit: 10_000,
          remaining: 10_000,
          percentage: 0.0
        }
      end
    end
    
    # Add combined total (note: YouTube combines both APIs into single quota)
    summary[:total] = {
      used: total_used,
      limit: 10_000,
      remaining: [10_000 - total_used, 0].max,
      percentage: (total_used.to_f / 10_000 * 100).round(2)
    }
    
    summary
  end
  
  # Clean up old tracking records (keep last 90 days only)
  #
  # Returns:
  #   Integer: Number of records deleted
  #
  # Example:
  #   deleted = YoutubeQuotaTracking.cleanup_old_records
  #   # => 45
  def self.cleanup_old_records(keep_days: 90)
    cutoff_date = keep_days.days.ago.to_date
    old_records = where('date < ?', cutoff_date)
    count = old_records.count
    
    if count > 0
      Rails.logger.info "[YouTube::Quota] 🧹 Deleting #{count} quota tracking records older than #{keep_days} days"
      old_records.delete_all
    end
    
    count
  end
  
  # ============================================================================
  # INSTANCE METHODS
  # ============================================================================
  
  # Check if quota limit is exceeded
  #
  # Returns:
  #   Boolean: true if quota_used >= quota_limit
  #
  # Example:
  #   tracking.quota_exceeded? # => false
  def quota_exceeded?
    quota_used >= quota_limit
  end
  
  # Get remaining quota for this tracking record
  #
  # Returns:
  #   Integer: Quota units remaining
  #
  # Example:
  #   tracking.remaining # => 9755
  def remaining
    [quota_limit - quota_used, 0].max
  end
  
  # Get usage percentage for this tracking record
  #
  # Returns:
  #   Float: Percentage of quota used
  #
  # Example:
  #   tracking.percentage_used # => 24.5
  def percentage_used
    (quota_used.to_f / quota_limit * 100).round(2)
  end
end

