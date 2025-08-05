class YoutubeDailyMetricsService
  WINDOW_DAYS = 28

  def initialize(user, subscription = nil)
    @user = user
    @subscription = subscription || @user.subscriptions.active.find_by(platform: 'youtube')
  end

  # Public: Ensure we have WINDOW_DAYS of metrics ending 2 days ago (accounting for YouTube API delay).
  # Returns ActiveRecord::Relation of YoutubeDailyMetric for the range.
  def get_last_28_days
    # Ensure auth token won't expire during this call
    YoutubeAuth.ensure_fresh_token(@user)
    return YoutubeDailyMetric.none unless @subscription

    # Use yesterday as end date to match YouTube Studio behavior
    # The estimation logic will handle filling in missing recent data due to API delay
    end_date = Date.yesterday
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
      # Use yesterday as end date to match YouTube Studio behavior  
      end_date = Date.yesterday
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
      return
    end

    # Fetch in a single range for efficiency
    fetch_start = dates.min
    fetch_end   = dates.max

    begin
      service.fetch_and_store_analytics_data(fetch_start, fetch_end)
    rescue => e
      Rails.logger.error "Failed to fetch YouTube analytics: #{e.message}"
      return
    end

    # For each date, write/overwrite YoutubeDailyMetric with conservative estimation
    dates.each do |date|
      cached = @subscription.youtube_analytics_data.find_by(date: date)

      status = nil
      views_value = nil

      if cached
        views_value = cached.views
        status = views_value.nil? ? 'missing' : 'success'

        # Attempt conservative estimation for missing data
        if %w[missing pending].include?(status)
          estimate = estimate_views_for_date(date)
          if estimate && estimate > 0
            views_value = estimate
            status = 'estimated'
          end
        end
      end

      # Bulletproof fallback: ensure status is always valid
      allowed_statuses = %w[success estimated pending missing errored]
      status = 'missing' unless allowed_statuses.include?(status)

      begin
        YoutubeDailyMetric.safe_upsert({
          user_id: @user.id,
          subscription_id: @subscription&.id,
          analytics_date: date,
          views: views_value,
          watch_time_hours: cached&.estimated_minutes_watched.to_f / 60.0,
          watch_time_minutes: cached&.estimated_minutes_watched.to_f,
          subscribers: cached&.net_subscribers,
          revenue: cached&.estimated_revenue.to_f,
          api_status: status,
          error_message: (status == 'missing' ? 'Data not yet available' : nil),
          created_at: Time.current,
          updated_at: Time.current
        })
        Rails.logger.info "[YT::MetricsService] ✅ Safe upsert successful for #{date}: #{views_value} views, status: #{status}"
      rescue => e
        Rails.logger.error "[YT::MetricsService] ❌ Safe upsert failed for #{date}: #{e.message}"
        # Don't re-raise to avoid breaking the entire batch
      end
    end
  end

  # Estimate views for a date using conservative analysis
  # Returns integer views or nil if estimation not possible.
  def estimate_views_for_date(date)
    return nil unless date && @subscription

    Rails.logger.info "🔮 [YT::Estimation] Starting conservative estimation for #{date}"

    begin
      # Gather recent historical data (reduced window)
      historical_metrics = YoutubeDailyMetric
                            .where(user_id: @user.id, analytics_date: (date - 14.days)...date)
                            .where(api_status: 'success')
                            .where.not(views: nil)
                            .order(:analytics_date)

      return nil if historical_metrics.count < 3

      # Use median of recent data for conservative estimate
      recent_views = historical_metrics.last(7).map(&:views).sort
      median_views = recent_views[recent_views.length / 2]

      # Apply very conservative factor (50% of median)
      conservative_estimate = (median_views * 0.5).round

      # Ensure minimum reasonable value
      final_estimate = [conservative_estimate, 10].max

      Rails.logger.info "🔮 [YT::Estimation] Conservative estimate for #{date}: #{final_estimate}"
      
      final_estimate
      
    rescue => e
      Rails.logger.warn "🔮 [YT::Estimation] Conservative estimation failed: #{e.message}"
      
      # Ultimate fallback: very small number
      25
    end
  end

  def gather_estimation_data_sources(date)
    # Gather 30 days of historical data for pattern analysis (reduced from 60)
    historical_start = date - 30.days
    historical_metrics = YoutubeDailyMetric
                          .where(user_id: @user.id, analytics_date: historical_start...date)
                          .where(api_status: 'success')
                          .where.not(views: nil)
                          .order(:analytics_date)
    
    # Get recent videos (last 14 days from target date, reduced from 30)
    recent_videos = @subscription.youtube_videos
                                 .where('published_at >= ? AND published_at <= ?', date - 14.days, date + 1.day)
                                 .order(:published_at)
    
    # Get view snapshots for trend analysis (reduced window)
    snapshots = YoutubeViewSnapshot
                 .where(user_id: @user.id, snapshot_date: (date - 7.days)..date)
                 .order(:snapshot_date)
    
    {
      historical_metrics: historical_metrics,
      recent_videos: recent_videos,
      snapshots: snapshots,
      target_date: date
    }
  end

  def estimate_from_historical_patterns(date, historical_metrics)
    return nil if historical_metrics.count < 5
    
    # Find similar dates (same day of week, similar timeframe)
    target_dow = date.wday
    similar_dates = historical_metrics.select { |m| m.analytics_date.wday == target_dow }
    
    return nil if similar_dates.empty?
    
    # Use median instead of weighted average for more conservative estimate
    similar_views = similar_dates.map(&:views).sort
    median_views = similar_views[similar_views.length / 2]
    
    # Apply conservative factor (reduce by 10%)
    (median_views * 0.9).round
  end

  def estimate_from_day_of_week_patterns(date, historical_metrics)
    return nil if historical_metrics.count < 7
    
    # Group historical data by day of week
    dow_groups = historical_metrics.group_by { |m| m.analytics_date.wday }
    target_dow = date.wday
    
    return nil unless dow_groups[target_dow]&.any?
    
    # Calculate conservative median for this day of week
    same_dow_views = dow_groups[target_dow].map(&:views).sort
    median_views = same_dow_views[same_dow_views.length / 2]
    
    # Apply conservative factor (reduce by 15%)
    (median_views * 0.85).round
  end

  def estimate_from_moving_averages(date, historical_metrics)
    return nil if historical_metrics.count < 3
    
    recent_views = historical_metrics.last(5).map(&:views).sort
    
    # Use median of recent data instead of average for conservative estimate
    median_recent = recent_views[recent_views.length / 2]
    
    # Apply very conservative factor (reduce by 20%)
    (median_recent * 0.8).round
  end

  def apply_conservative_bounds(estimate, data_sources)
    # Apply very strict bounds based on historical data
    if data_sources[:historical_metrics].any?
      recent_views = data_sources[:historical_metrics].last(10).map(&:views).sort
      min_bound = recent_views.first # Minimum of recent days
      max_bound = recent_views.last # Maximum of recent days
      
      # Further constrain to prevent outliers
      estimate = [[estimate, min_bound].max, max_bound].min
    end
    
    # Ensure very reasonable minimum values
    estimate = [estimate, 10].max # At least 10 views per day
    
    # Apply conservative day-of-week adjustments (smaller adjustments)
    target_date = data_sources[:target_date]
    case target_date.wday
    when 0, 6 # Sunday, Saturday
      estimate *= 0.9 # Small reduction for weekends
    when 1, 2 # Monday, Tuesday  
      estimate *= 1.05 # Very small boost for strong weekdays
    end
    
    estimate
  end

  def fallback_conservative_estimation(date)
    Rails.logger.info "🔮 [YT::Estimation] Using very conservative fallback estimation for #{date}"
    
    # Simple fallback: use median of recent data
    recent_metrics = YoutubeDailyMetric
                      .where(user_id: @user.id)
                      .where(api_status: 'success')
                      .where.not(views: nil)
                      .order(:analytics_date)
                      .last(7)
    
    if recent_metrics.any?
      views_array = recent_metrics.map(&:views).sort
      median_views = views_array[views_array.length / 2]
      # Apply very conservative reduction (50% of median)
      return (median_views * 0.5).round
    end
    
    # Ultimate conservative fallback: very small number
    50
  end
end 