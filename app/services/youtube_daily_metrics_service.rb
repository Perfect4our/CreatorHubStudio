class YoutubeDailyMetricsService
  WINDOW_DAYS = 28

  def initialize(user)
    @user = user
    @subscription = @user.subscriptions.active.find_by(platform: 'youtube')
  end

  # Public: Ensure we have WINDOW_DAYS of metrics ending 2 days ago (accounting for YouTube API delay).
  # Returns ActiveRecord::Relation of YoutubeDailyMetric for the range.
  def get_last_28_days
    # Ensure auth token won't expire during this call
    YoutubeAuth.ensure_fresh_token(@user)
    return YoutubeDailyMetric.none unless @subscription

    # YouTube Analytics API has 1-2 day delay, so end 2 days ago instead of yesterday
    end_date = 2.days.ago.to_date
    start_date = end_date - (WINDOW_DAYS - 1).days

    Rails.logger.info "[YT::Metrics] get_last_28_days user=#{@user.id} range=#{start_date}..#{end_date}"

    # Prefetch existing metrics
    metrics_by_date = YoutubeDailyMetric
                        .where(user_id: @user.id, analytics_date: start_date..end_date)
                        .index_by(&:analytics_date)

    # Log the DB results for this range
    puts "DB Results for user_id=#{@user.id}, range=#{start_date}..#{end_date}:"
    (start_date..end_date).each do |d|
      m = metrics_by_date[d]
      if m
        puts "  #{d}: views=#{m.views.inspect}, api_status=#{m.api_status}, created_at=#{m.created_at}"
      else
        puts "  #{d}: MISSING"
      end
    end

    # Identify missing / errored / placeholder records
    missing_dates = []
    (start_date..end_date).each do |d|
      m = metrics_by_date[d]
      recent = m && m.updated_at > 6.hours.ago
      if m.nil? || (!recent && %w[missing pending errored].include?(m.api_status))
        missing_dates << d
      end
    end

    if missing_dates.any?
      Rails.logger.info "[YT::Metrics] user=#{@user.id} missing_dates=#{missing_dates.join(',')} (#{missing_dates.size})"
      fetch_missing_days_from_youtube(missing_dates)
    end

    # Return (possibly newly created) metrics for the window
    YoutubeDailyMetric.where(user_id: @user.id, analytics_date: start_date..end_date).order(:analytics_date)
  end

  # Convenience alias so we can simply run `YoutubeDailyMetricsService.new(user).call`
  def call
    get_last_28_days
  end

  # Class-level convenience: fetch the last 28 days for a user and always
  # return an array of hashes safe for JSON serialization. Each hash has:
  #   - date (Date)
  #   - views (Integer, default 0)
  #   - status (String)
  # If the user is nil or any error occurs, an empty array is returned so that
  # the API never crashes.
  def self.get_last_28_days(user)
    return [] unless user

    begin
      # YouTube Analytics API has 1-2 day delay, so end 2 days ago instead of yesterday
      end_date = 2.days.ago.to_date
      start_date = end_date - (WINDOW_DAYS - 1).days
      
      metrics = YoutubeDailyMetric.where(user_id: user.id)
                                   .where(analytics_date: start_date..end_date)
                                   .order(:analytics_date)

      metrics.map do |m|
        {
          date: m.analytics_date,
          views: m.views || 0,
          status: m.api_status
        }
      end
    rescue => e
      Rails.logger.error "[YT::MetricsService] Failed for user #{user&.id}: #{e.message}"
      []
    end
  end

  # Returns an array of hashes for the last 28 days ending yesterday:
  # [{ date: Date, views: Integer, estimated: Boolean }]
  def self.get_last_28_days_with_estimates(user)
    return [] unless user

    end_date = Date.yesterday
    start_date = end_date - 27.days
    dates = (start_date..end_date).to_a

    # Fetch analytics metrics
    metrics = YoutubeDailyMetric.where(user_id: user.id, analytics_date: start_date..end_date)
                              .index_by(&:analytics_date)

    # Fetch snapshots (need previous day for diff)
    snapshots = YoutubeViewSnapshot.where(user_id: user.id, snapshot_date: (start_date - 1)..end_date)
                                  .order(:snapshot_date)
                                  .index_by(&:snapshot_date)

    result = []
    dates.each do |date|
      metric = metrics[date]
      if metric && metric.api_status == 'success' && metric.views.present?
        result << { date: date, views: metric.views, estimated: false }
      else
        # Estimate using snapshot diff
        prev = snapshots[date - 1]
        curr = snapshots[date]
        if prev && curr && curr.total_views && prev.total_views
          est_views = curr.total_views - prev.total_views
          est_views = 0 if est_views < 0 # handle resets
          result << { date: date, views: est_views, estimated: true }
        else
          result << { date: date, views: nil, estimated: true }
        end
      end
    end
    result
  end

  private

  def fetch_missing_days_from_youtube(dates)
    return unless @subscription

    service = YoutubeService.new(@subscription)
    unless service.analytics_api_available?
      Rails.logger.warn "YouTube Analytics API not available for subscription #{@subscription.id}"
      mark_dates_status(dates, 'errored', 'Analytics API unavailable')

      YoutubeApiLog.create!(
        user: @user,
        operation: 'fetch_missing_days_from_youtube',
        analytics_date: nil,
        error_message: 'Analytics API unavailable',
        metadata: { dates: dates }
      )

      return
    end

    # Fetch in a single range for efficiency
    fetch_start = dates.min
    fetch_end   = dates.max

    begin
      service.fetch_and_store_analytics_data(fetch_start, fetch_end)
    rescue => e
      Rails.logger.error "Failed to fetch YouTube analytics: #{e.message}"
      mark_dates_status(dates, 'errored', e.message)

      YoutubeApiLog.create!(
        user: @user,
        operation: 'fetch_missing_days_from_youtube',
        analytics_date: nil,
        error_message: e.message,
        metadata: { dates: dates }
      )
      return
    end

    # For each date, write/overwrite YoutubeDailyMetric
    today = Time.zone.today
    recent_dates = [today, today - 1]
    dates.each do |date|
      cached = @subscription.youtube_analytics_data.find_by(date: date)

      status = nil
      views_value = nil

      if cached
        views_value = cached.views
        status = views_value.nil? ? 'missing' : 'success'

        # Attempt estimation for any missing or pending day
        if %w[missing pending].include?(status)
          estimate = estimate_views_for_date(date)
          if estimate && estimate > 0
            views_value = estimate
            status = 'estimated'
          elsif !cached
            available_views = YoutubeDailyMetric
                                .where(user_id: @user.id)
                                .where.not(views: nil)
                                .pluck(:views)
            if available_views.any?
              views_value = available_views.sum / available_views.size
              status = 'estimated'
            else
              views_value = nil
              status = 'pending'
            end
          end
        end
      end

      # Bulletproof fallback: ensure status is always valid
      allowed_statuses = %w[success estimated pending missing errored]
      status = 'missing' unless allowed_statuses.include?(status)

      YoutubeDailyMetric.upsert({
        user_id: @user.id,
        analytics_date: date,
        views: views_value,
        watch_time_hours: cached&.estimated_minutes_watched.to_f / 60.0,
        subscribers: cached&.net_subscribers,
        revenue: cached&.estimated_revenue.to_f,
        api_status: status,
        error_message: (status == 'missing' ? 'Data not yet available' : nil),
        created_at: Time.current,
        updated_at: Time.current
      }, unique_by: :index_yt_daily_metrics_on_user_and_date)
    end

    # Secondary pass: fetch individually any still-missing days (max 2 extra attempts)
    remaining_missing = dates.select do |d|
      m = YoutubeDailyMetric.find_by(user_id: @user.id, analytics_date: d)
      m.nil? || %w[missing pending errored].include?(m.api_status)
    end

    remaining_missing.each do |d|
      2.times do |attempt|
        begin
          service.fetch_and_store_analytics_data(d, d)
          break
        rescue => e
          Rails.logger.warn "Retry #{attempt+1} for #{d} failed: #{e.message}"
          sleep 1
        end
      end
    end
  end

  def mark_dates_status(dates, status, message)
    dates.each do |date|
      YoutubeDailyMetric.upsert({
        user_id: @user.id,
        analytics_date: date,
        api_status: status,
        error_message: message,
        created_at: Time.current,
        updated_at: Time.current
      }, unique_by: :index_yt_daily_metrics_on_user_and_date)
    end
  end

  # Estimate views for a date using Data API channel totals as fallback
  # Returns integer views or nil if estimation not possible.
  def estimate_views_for_date(date)
    return nil unless date && @subscription

    begin
      yt_service = YoutubeService.new(@subscription)
      channel_info = yt_service.get_channel_info
      return nil unless channel_info[:view_count].present?

      total_today = channel_info[:view_count].to_i

      # Get previous day total (cached or analytics)
      prev_total = @subscription.youtube_analytics_data.find_by(date: date - 1)&.views
      return nil unless prev_total.present? && prev_total > 0

      estimate = total_today - prev_total
      return nil if estimate.negative?

      estimate
    rescue => e
      Rails.logger.warn "Estimate views fallback failed: #{e.message}"
      nil
    end
  end
end 