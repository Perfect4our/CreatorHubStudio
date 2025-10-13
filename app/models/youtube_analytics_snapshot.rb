class YoutubeAnalyticsSnapshot < ApplicationRecord
  belongs_to :user

  validates :platform, :analytics_date, presence: true
  validates :views, :watch_time_hours, :subscribers_gained, :estimated_revenue_usd, presence: true
  validates :analytics_date, uniqueness: { scope: [ :user_id, :platform ] }

  scope :for_user_and_range, ->(user_id, start_date, end_date) {
    where(user_id: user_id, platform: "youtube", analytics_date: start_date..end_date)
      .order(:analytics_date)
  }

  # Refresh or fetch snapshots for the given user covering yesterday to 28 days ago.
  # Returns an array of dates that could not be fetched (e.g., not yet available from YouTube API)
  def self.refresh_user_analytics!(user)
    return [] unless user

    # Only proceed if the user has an active YouTube subscription
    subscription = user.subscriptions.active.find_by(platform: "youtube")
    return [] unless subscription

    service = YoutubeService.new(subscription)
    return [] unless service.analytics_api_available?

    end_date   = Date.yesterday
    start_date = 27.days.ago.to_date

    refresh_threshold_hours = 6

    # Collect existing snapshots in range
    snapshots_by_date = YoutubeAnalyticsSnapshot
                          .where(user_id: user.id, platform: "youtube", analytics_date: start_date..end_date)
                          .index_by(&:analytics_date)

    # Decide which dates are missing or stale (>24h old)
    dates_to_refresh = (start_date..end_date).select do |date|
      snap = snapshots_by_date[date]

      # Refresh conditions:
      # 1. Missing snapshot
      # 2. Snapshot views zero AND older than threshold (likely placeholder)
      # 3. Snapshot stale (> threshold)
      # 4. Always refresh yesterday (end_date) to get latest numbers

      missing = snap.nil?
      placeholder_zero = snap&.views.to_i.zero? && snap&.fetched_at && snap.fetched_at < refresh_threshold_hours.hours.ago
      stale = snap && snap.fetched_at < refresh_threshold_hours.hours.ago

      date == end_date || missing || placeholder_zero || stale
    end

    # No work needed
    return [] if dates_to_refresh.empty?

    # Fetch analytics in a single range covering earliest to latest needed
    fetch_start = dates_to_refresh.min
    fetch_end   = dates_to_refresh.max

    service.fetch_and_store_analytics_data(fetch_start, fetch_end)

    # Re-evaluate which dates are still missing after fetch (could be unavailable)
    refreshed = YoutubeAnalyticsSnapshot
                  .where(user_id: user.id, platform: "youtube", analytics_date: dates_to_refresh)
                  .pluck(:analytics_date)

    dates_to_refresh - refreshed # return unresolved dates
  rescue => e
    Rails.logger.error "Analytics refresh failed for user \\#{user.id}: \\#{e.message}"
    []
  end
end
