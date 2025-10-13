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

    # Use current date to include today's estimated data
    # The estimation logic will handle filling in missing recent data due to API delay
    end_date = Date.current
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

  # Returns an array of hashes for the last 28 days including today:
  # [{ date: Date, views: Integer, estimated: Boolean }]
  def self.get_last_28_days_with_estimates(user)
    return [] unless user

    end_date = Date.current
    start_date = end_date - 27.days
    dates = (start_date..end_date).to_a

    # Fetch analytics metrics
    metrics = YoutubeDailyMetric.where(user_id: user.id, analytics_date: start_date..end_date)
                              .index_by(&:analytics_date)

    # Fetch channel snapshots (need previous day for diff calculation)
    # Get daily snapshots using the new YoutubeChannelSnapshot model
    snapshot_data = YoutubeChannelSnapshot
                     .where(user_id: user.id)
                     .where(snapshot_at: (start_date - 1).beginning_of_day..end_date.end_of_day)
                     .order(snapshot_at: :desc)
    
    # Group by date and take most recent snapshot for each day
    snapshots = {}
    snapshot_data.each do |snapshot|
      date = snapshot.snapshot_at.to_date
      snapshots[date] ||= snapshot # Take first (most recent) snapshot for each date
    end

    result = []
    dates.each do |date|
      metric = metrics[date]
      if metric && metric.api_status == 'success' && !metric.views.nil?
        # Official data from YouTube Analytics API
        result << { date: date, views: metric.views, estimated: false }
      elsif metric && metric.api_status == 'estimated' && !metric.views.nil?
        # Data exists but marked as estimated (from snapshot job)
        result << { date: date, views: metric.views, estimated: true }
      else
        # Estimate using snapshot diff with spike protection
        prev = snapshots[date - 1]
        curr = snapshots[date]
        if prev && curr && curr.cumulative_views && prev.cumulative_views
          est_views = curr.cumulative_views - prev.cumulative_views
          est_views = 0 if est_views < 0 # handle resets
          
          # 🛡️ SPIKE PROTECTION: Validate that the difference is realistic
          # Reject any daily view estimate over 10,000 views/day as likely corrupted data
          max_realistic_daily_views = 10_000
          
          if est_views > max_realistic_daily_views
            Rails.logger.warn "[YT::SpikeProtection] 🚨 Rejecting unrealistic snapshot difference for #{date}: #{est_views} views (prev: #{prev.cumulative_views}, curr: #{curr.cumulative_views})"
            Rails.logger.warn "[YT::SpikeProtection] 🛡️ Using nil instead to prevent chart spikes"
            result << { date: date, views: nil, estimated: true }
          else
            result << { date: date, views: est_views, estimated: true }
          end
        else
          result << { date: date, views: nil, estimated: true }
        end
      end
    end
    result
  end

  # Get single channel data with original color from multi-channel sorting
  # Returns: { metrics: [...], color: {...}, channel_name: "..." }
  def self.get_single_channel_data_with_estimates(user, subscription_id)
    return { metrics: [], color: nil, channel_name: nil } unless user && subscription_id

    # First get the multi-channel data to determine proper sorting and colors
    multi_data = get_multi_channel_data_with_estimates(user)
    
    # Find the subscription and its position in the sorted list
    subscription = user.subscriptions.active.find_by(id: subscription_id, platform: 'youtube')
    return { metrics: [], color: nil, channel_name: nil } unless subscription

    channel_name = subscription.account_name || subscription.display_name
    
    # Define the same color palette used in the API controller
    channel_colors = [
      { name: 'Blue', primary: '#2563eb', light: '#3b82f6', estimated: '#60a5fa' },
      { name: 'Green', primary: '#059669', light: '#10b981', estimated: '#34d399' },
      { name: 'Purple', primary: '#7c3aed', light: '#8b5cf6', estimated: '#a78bfa' },
      { name: 'Orange', primary: '#ea580c', light: '#f97316', estimated: '#fb923c' },
      { name: 'Pink', primary: '#db2777', light: '#ec4899', estimated: '#f472b6' },
      { name: 'Indigo', primary: '#4f46e5', light: '#6366f1', estimated: '#818cf8' },
      { name: 'Teal', primary: '#0d9488', light: '#14b8a6', estimated: '#5eead4' },
      { name: 'Red', primary: '#dc2626', light: '#ef4444', estimated: '#f87171' }
    ]
    
    # Find the channel in the sorted multi-channel data to get its color index
    channel_index = 0
    multi_data[:channels].keys.each_with_index do |sorted_channel_name, index|
      if sorted_channel_name == channel_name
        channel_index = index
        break
      end
    end
    
    # Get the color for this channel (based on its position in view-sorted order)
    channel_color = channel_colors[channel_index % channel_colors.length]
    
    # Get the metrics for this specific channel
    channel_metrics = multi_data[:channels][channel_name] || []
    
    Rails.logger.info "[YT::SingleChannel] Channel: #{channel_name}, Index: #{channel_index}, Color: #{channel_color[:name]}"
    
    {
      metrics: channel_metrics,
      color: channel_color,
      channel_name: channel_name
    }
  rescue => e
    Rails.logger.error "[YT::SingleChannel] Error getting single channel data: #{e.message}"
    { metrics: [], color: nil, channel_name: nil }
  end

  # Public: Get 28 days of metrics for multiple channels with estimates
  # Returns hash with channel-specific data:
  # {
  #   channels: {
  #     'Channel Name 1' => [{ date: Date, views: Integer, estimated: Boolean, subscription_id: Integer }],
  #     'Channel Name 2' => [...]
  #   },
  #   aggregated: [{ date: Date, views: Integer, estimated: Boolean }]
  # }
  def self.get_multi_channel_data_with_estimates(user)
    return { channels: {}, aggregated: [] } unless user

    end_date = Date.yesterday
    start_date = end_date - 27.days
    dates = (start_date..end_date).to_a

    # Get all active YouTube subscriptions for the user
    youtube_subscriptions = user.subscriptions.active.where(platform: 'youtube').includes(:youtube_daily_metrics)
    
    return { channels: {}, aggregated: [] } if youtube_subscriptions.empty?

    Rails.logger.info "[YT::MultiChannel] Processing #{youtube_subscriptions.count} channels for user #{user.id}"

    # Sort subscriptions by total views (highest first) for color assignment
    subscription_view_totals = {}
    youtube_subscriptions.each do |subscription|
      total_views = YoutubeDailyMetric.where(
        subscription_id: subscription.id, 
        analytics_date: start_date..end_date
      ).sum(:views) || 0
      subscription_view_totals[subscription.id] = total_views
    end
    
    # Sort subscriptions by total views (descending)
    youtube_subscriptions = youtube_subscriptions.sort_by { |sub| -subscription_view_totals[sub.id] }
    
    Rails.logger.info "[YT::MultiChannel] Channel sorting by views: #{youtube_subscriptions.map { |s| "#{s.display_name} (#{subscription_view_totals[s.id]} views)" }.join(', ')}"

    channels_data = {}
    aggregated_by_date = Hash.new { |h, k| h[k] = { total_views: 0, has_estimated: false } }

    youtube_subscriptions.each do |subscription|
      channel_name = subscription.display_name
      Rails.logger.info "[YT::MultiChannel] Processing channel: #{channel_name} (ID: #{subscription.id})"

      # Fetch metrics for this specific subscription
      metrics = YoutubeDailyMetric.where(
        subscription_id: subscription.id, 
        analytics_date: start_date..end_date
      ).index_by(&:analytics_date)

      # Fetch channel snapshots for this specific subscription
      # Per-subscription snapshots for accurate channel-specific data
      snapshot_data = YoutubeChannelSnapshot
                       .where(subscription_id: subscription.id)
                       .where(snapshot_at: (start_date - 1).beginning_of_day..end_date.end_of_day)
                       .order(snapshot_at: :desc)
      
      # Group by date and take most recent snapshot for each day
      snapshots = {}
      snapshot_data.each do |snapshot|
        date = snapshot.snapshot_at.to_date
        snapshots[date] ||= snapshot
      end

      channel_result = []
      dates.each do |date|
        metric = metrics[date]
        
        if metric && metric.api_status == 'success' && !metric.views.nil?
          # Official data from YouTube Analytics API
          views = metric.views
          estimated = false
        elsif metric && metric.api_status == 'estimated' && !metric.views.nil?
          # Data exists but marked as estimated (from snapshot job)
          views = metric.views
          estimated = true
        else
          # Estimate using this channel's snapshot data
          prev = snapshots[date - 1]
          curr = snapshots[date]
          if prev && curr && curr.cumulative_views && prev.cumulative_views
            est_views = curr.cumulative_views - prev.cumulative_views
            est_views = 0 if est_views < 0
            views = est_views
            estimated = true
          else
            views = nil
            estimated = true
          end
        end

        channel_result << { 
          date: date, 
          views: views, 
          estimated: estimated,
          subscription_id: subscription.id,
          channel_name: channel_name
        }

        # Aggregate for combined view (only if views is not nil)
        if views
          aggregated_by_date[date][:total_views] += views
          aggregated_by_date[date][:has_estimated] = true if estimated
        end
      end

      channels_data[channel_name] = channel_result
    end

    # Create aggregated data array
    aggregated = dates.map do |date|
      agg_data = aggregated_by_date[date]
      {
        date: date,
        views: agg_data[:total_views] > 0 ? agg_data[:total_views] : nil,
        estimated: agg_data[:has_estimated]
      }
    end

    Rails.logger.info "[YT::MultiChannel] Completed processing. Channels: #{channels_data.keys.join(', ')}"

    {
      channels: channels_data,
      aggregated: aggregated
    }
  rescue => e
    Rails.logger.error "[YT::MultiChannel] Error processing multi-channel data: #{e.message}"
    Rails.logger.error "[YT::MultiChannel] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    # Return empty structure on error for graceful degradation
    { channels: {}, aggregated: [] }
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
      # Look for existing data in the consolidated youtube_daily_metrics table
      cached = @subscription.youtube_daily_metrics.find_by(analytics_date: date)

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
    
    # Get channel snapshots for trend analysis (reduced window)
    # Use new YoutubeChannelSnapshot model with cumulative data
    snapshot_data = YoutubeChannelSnapshot
                     .where(subscription_id: @subscription.id)
                     .where(snapshot_at: (date - 7.days).beginning_of_day..date.end_of_day)
                     .order(snapshot_at: :desc)
    
    # Group by date and take most recent snapshot for each day
    snapshots = {}
    snapshot_data.each do |snapshot|
      snap_date = snapshot.snapshot_at.to_date
      snapshots[snap_date] ||= snapshot
    end
    
    {
      historical_metrics: historical_metrics,
      recent_videos: recent_videos,
      snapshots: snapshots.values,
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

  # Returns estimated data for a specific subscription/channel
  # This provides per-channel estimated views instead of distributing equally across all channels
  def self.get_last_28_days_with_estimates_for_subscription(subscription)
    get_period_with_estimates_for_subscription(subscription, 28)
  end

  # Generic method for getting any period with estimates for a subscription
  def self.get_period_with_estimates_for_subscription(subscription, days_count)
    return [] unless subscription&.platform == 'youtube'

    end_date = Date.current
    start_date = end_date - (days_count - 1).days
    dates = (start_date..end_date).to_a

    # For longer periods, use caching to avoid repeated calculations
    # Include user_id to prevent cross-user cache contamination in multi-channel scenarios
    cache_key = "yt_estimates_v2_#{subscription.user_id}_#{subscription.id}_#{days_count}_#{end_date.strftime('%Y%m%d')}"
    
    Rails.cache.fetch(cache_key, expires_in: 2.hours) do
      # Fetch analytics metrics for this specific subscription
      metrics = YoutubeDailyMetric.where(subscription_id: subscription.id, analytics_date: start_date..end_date)
                                .index_by(&:analytics_date)

      # Note: Snapshots are now stored in YoutubeChannelSnapshot model
      # YoutubeDailyMetric contains daily deltas, YoutubeChannelSnapshot contains cumulative totals

      # Get all user's YouTube subscriptions for proportional distribution
      user_youtube_subscriptions = subscription.user.subscriptions.active.where(platform: 'youtube')

      result = []
      dates.each do |date|
        metric = metrics[date]
        if metric && metric.api_status == 'success' && !metric.views.nil?
          # Official data from YouTube Analytics API
          result << { date: date, views: metric.views, estimated: false, subscription_id: subscription.id }
        elsif metric && metric.api_status == 'missing' && !metric.views.nil?
          # Data exists but marked as estimated/missing
          result << { date: date, views: metric.views, estimated: true, subscription_id: subscription.id }
        else
          # No data available - return 0 for missing dates
          result << { 
            date: date, 
            views: 0, 
            estimated: true, 
            subscription_id: subscription.id 
          }
        end
      end

      Rails.logger.info "[YT::MetricsService] Per-channel estimates for subscription #{subscription.id}: #{days_count} days, #{result.count { |r| r[:estimated] }} estimated"
      result
    end
  end

  # Get aggregated multi-channel data for any period (for charts)
  def self.get_period_with_estimates(user, days_count, channel_mode = 'all')
    return [] unless user

    end_date = Date.current
    start_date = end_date - (days_count - 1).days
    
    # Use caching for longer periods to improve performance
    # Updated cache key to prevent cross-contamination in multi-channel scenarios
    cache_key = "yt_multi_estimates_v2_#{user.id}_#{days_count}_#{channel_mode}_#{end_date.strftime('%Y%m%d')}"
    
    Rails.cache.fetch(cache_key, expires_in: 2.hours) do
      youtube_subscriptions = user.subscriptions.active.where(platform: 'youtube')
      
      # Check if channel_mode is a specific channel ID
      if channel_mode.is_a?(Integer) || (channel_mode.is_a?(String) && channel_mode.match?(/^\d+$/))
        # Individual channel mode - return single channel data
        subscription = user.subscriptions.active.find_by(id: channel_mode.to_i)
        if subscription
          Rails.logger.info "[YT::Service] Individual channel mode: #{subscription.account_name} (#{channel_mode})"
          get_period_with_estimates_for_subscription(subscription, days_count)
        else
          Rails.logger.warn "[YT::Service] Channel #{channel_mode} not found for user #{user.id}"
          []
        end
      elsif youtube_subscriptions.count == 1
        # Single channel - use existing method
        get_period_with_estimates_for_subscription(youtube_subscriptions.first, days_count)
      elsif channel_mode == 'total'
        # Total mode - combine all channels into single aggregated data
        Rails.logger.info "[YT::Service] Total mode: combining #{youtube_subscriptions.count} channels"
        build_total_aggregated_data(user, youtube_subscriptions, start_date, end_date)
      else
        # Multi-channel mode ('all') - show separate lines for each channel
        Rails.logger.info "[YT::Service] Multi-channel mode: #{youtube_subscriptions.count} channels"
        build_multi_channel_data(user, youtube_subscriptions, start_date, end_date)
      end
    end
  end

  private

  # Build multi-channel aggregated data for any period
  def self.build_multi_channel_data(user, youtube_subscriptions, start_date, end_date)
    dates = (start_date..end_date).to_a
    channels = {}
    aggregated_by_date = {}

    # Initialize aggregated data structure
    dates.each { |date| aggregated_by_date[date] = { date: date, views: 0, estimated: false } }

    # Define colors for each channel
    channel_colors = [
      { primary: '#2563eb', light: '#93c5fd', estimated: '#fbbf24' }, # Blue
      { primary: '#16a34a', light: '#86efac', estimated: '#f59e0b' }, # Green
      { primary: '#dc2626', light: '#fca5a5', estimated: '#d97706' }, # Red
      { primary: '#7c3aed', light: '#c4b5fd', estimated: '#ea580c' }, # Purple
      { primary: '#0891b2', light: '#67e8f9', estimated: '#c2410c' }  # Cyan
    ]

    # Sort channels by total views in the period (highest first)
    # This ensures the channel with most views gets blue (index 0), second gets green (index 1), etc.
    subscription_totals = youtube_subscriptions.map do |subscription|
      days_count = (end_date - start_date).to_i + 1
      channel_data = get_period_with_estimates_for_subscription(subscription, days_count)
      total_views = channel_data.sum { |point| point[:views] || 0 }
      { subscription: subscription, total_views: total_views, data: channel_data }
    end.sort_by { |item| -item[:total_views] } # Sort descending (highest views first)
    
    Rails.logger.info "[YT::MultiChannel] Channel ranking by views: #{subscription_totals.map { |item| "#{item[:subscription].account_name}: #{item[:total_views]} views" }.join(', ')}"
    
    # Get data for each channel with proper formatting (now sorted by total views)
    subscription_totals.each_with_index do |item, index|
      subscription = item[:subscription]
      channel_data = item[:data] # Use pre-calculated data to avoid duplicate calls
      
      # Format channel data for multi-channel chart
      channels[subscription.account_name] = {
        data: channel_data,
        colors: channel_colors[index % channel_colors.length],
        subscription_id: subscription.id
      }

      # Aggregate views across all channels for fallback
      channel_data.each do |point|
        date = point[:date]
        if aggregated_by_date[date]
          aggregated_by_date[date][:views] += point[:views] || 0
          # Mark as estimated if any channel data is estimated
          aggregated_by_date[date][:estimated] ||= point[:estimated]
        end
      end
    end

    Rails.logger.info "[YT::MultiChannel] Built multi-channel data: #{channels.keys.join(', ')}"

    # Return in expected format for multi-channel charts
    {
      type: 'multi_channel',
      channels: channels,
      aggregated: aggregated_by_date.values
    }
  end

  # Build total aggregated data (single line combining all channels)
  def self.build_total_aggregated_data(user, youtube_subscriptions, start_date, end_date)
    dates = (start_date..end_date).to_a
    aggregated_by_date = {}

    # Initialize aggregated data structure
    dates.each { |date| aggregated_by_date[date] = { date: date, views: 0, estimated: false } }

    # Get data for each channel and combine
    youtube_subscriptions.each do |subscription|
      days_count = (end_date - start_date).to_i + 1
      channel_data = get_period_with_estimates_for_subscription(subscription, days_count)

      # Aggregate views across all channels into single totals
      channel_data.each do |point|
        date = point[:date]
        if aggregated_by_date[date]
          aggregated_by_date[date][:views] += point[:views] || 0
          # Mark as estimated if any channel data is estimated
          aggregated_by_date[date][:estimated] ||= point[:estimated]
        end
      end
    end

    # Return as simple array (single aggregated line)
    aggregated_by_date.values.map do |data|
      {
        date: data[:date],
        views: data[:views],
        estimated: data[:estimated]
      }
    end
  end

  # Estimates views for a specific channel on a specific date
  # Uses historical performance ratio instead of equal distribution
  def self.estimate_channel_views_for_date(subscription, date, snapshots, user_youtube_subscriptions)
    return nil unless snapshots[date - 1] && snapshots[date]

    prev_snapshot = snapshots[date - 1]
    curr_snapshot = snapshots[date]
    
    return nil unless curr_snapshot.total_views && prev_snapshot.total_views

    total_estimated_views = curr_snapshot.total_views - prev_snapshot.total_views
    return 0 if total_estimated_views <= 0
    
    # 🛡️ SPIKE PROTECTION: Validate that the snapshot difference is realistic for the entire user
    # If the total difference is unrealistic, don't estimate for any channel
    max_realistic_total_daily_views = 50_000  # Conservative limit for total across all channels
    
    if total_estimated_views > max_realistic_total_daily_views
      Rails.logger.warn "[YT::ChannelEstimation] 🚨 Rejecting unrealistic total snapshot difference for #{date}: #{total_estimated_views} views (prev: #{prev_snapshot.total_views}, curr: #{curr_snapshot.total_views})"
      Rails.logger.warn "[YT::ChannelEstimation] 🛡️ Returning nil to prevent channel-specific spikes"
      return nil
    end

    # Calculate this channel's historical performance ratio
    # Look at the last 7 days of official data to determine this channel's share
    historical_start = date - 7.days
    historical_end = date - 1.day

    # Get official metrics for all channels in the recent period
    all_channel_metrics = YoutubeDailyMetric.where(
      subscription_id: user_youtube_subscriptions.pluck(:id),
      analytics_date: historical_start..historical_end,
      api_status: 'success'
    ).where.not(views: nil)

    # Calculate this channel's historical share
    this_channel_views = all_channel_metrics.where(subscription_id: subscription.id).sum(:views)
    total_all_channels_views = all_channel_metrics.sum(:views)

    if total_all_channels_views > 0
      channel_ratio = this_channel_views.to_f / total_all_channels_views
      estimated_views = (total_estimated_views * channel_ratio).round
      
      Rails.logger.debug "[YT::Estimation] Channel #{subscription.id} ratio: #{(channel_ratio * 100).round(1)}% (#{this_channel_views}/#{total_all_channels_views}) -> #{estimated_views} views"
      
      return estimated_views
    else
      # Fallback: equal distribution if no historical data
      channel_count = user_youtube_subscriptions.count
      return (total_estimated_views / channel_count.to_f).round
    end
  end

  # Clear cache for a specific channel to ensure fresh data after reconnection
  def self.clear_channel_cache(subscription)
    # Clear all cache entries for this specific channel
    cache_patterns = [
      "yt_estimates_v2_#{subscription.user_id}_#{subscription.id}_*",
      "yt_multi_estimates_v2_#{subscription.user_id}_*"
    ]
    
    cache_patterns.each do |pattern|
      Rails.cache.delete_matched(pattern)
    end
    
    Rails.logger.info "[YT::Cache] Cleared cache for subscription #{subscription.id} (#{subscription.account_name})"
  end
end 