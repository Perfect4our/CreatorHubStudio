class Api::V1::DashboardController < ApplicationController
      before_action :authenticate_user!
      
    # GET /api/v1/dashboard/top_videos with versioned caching
  def top_videos
    # Get user's active subscriptions
    subscriptions = current_user.subscriptions.active

    if subscriptions.empty?
      return respond_to do |format|
        format.html { render plain: "No connected accounts", status: 200 }
        format.json { render json: { success: true, loading: false, ready: true, videos: [], count: 0, timestamp: Time.current.iso8601 } }
      end
    end

    # Use unified AnalyticsCache
    subscription_ids = subscriptions.pluck(:id)
    scope_params = { subscription_ids: subscription_ids, type: 'top_videos' }
    
    result = AnalyticsCache.fetch(:videos, current_user.id, scope_params) do
      compute_top_videos_with_cache(subscriptions)
    end

    # Check if result contains a "still syncing" error and convert it to a proper loading state
    if result.is_a?(Hash) && result[:error]&.include?("still syncing")
      Rails.logger.info "[Dashboard API] ⏳ Converting 'still syncing' error to loading state"
      result = {
        success: true,
        loading: true,
        ready: false,
        videos: [],
        count: 0,
        message: "Data still syncing - videos will appear once initial sync completes",
        timestamp: Time.current.iso8601
      }
    end

    respond_to do |format|
      format.html { render_top_videos_html_with_data(result) }
      format.json { render json: result }
    end
  rescue => e
    Rails.logger.info "[Dashboard API] 🔄 Top videos response: #{e.message}"
    
    # If this is a "data still syncing" error, return a proper "loading" response
    # instead of an error, so the frontend can keep polling
    if e.message.include?("still syncing") || e.message.include?("not ready")
      Rails.logger.info "[Dashboard API] ⏳ Data still syncing - returning loading state"
      
      respond_to do |format|
        format.html { render plain: "Loading videos...", status: 200 }
        format.json { 
          render json: { 
            success: true, 
            loading: true, 
            ready: false, 
            videos: [], 
            count: 0, 
            message: "Data still syncing",
            timestamp: Time.current.iso8601 
          } 
        }
      end
    else
      # Real error - return error response
      Rails.logger.error "[Dashboard API] ❌ Error fetching top videos: #{e.message}"
      Rails.logger.error "[Dashboard API] Backtrace: #{e.backtrace.first(5).join('\n')}"

      respond_to do |format|
        format.html { render plain: "Error loading videos", status: 500 }
        format.json { render json: { success: false, error: "Failed to fetch videos" }, status: 500 }
      end
    end
  end

  # GET /api/v1/dashboard/platform_insights
  def platform_insights
    @platform = params[:platform] || 'all'
    
    respond_to do |format|
      format.html { render_platform_insights_html }
      format.json { render_platform_insights_json }
    end
  rescue => e
    Rails.logger.error "[Dashboard API] ❌ Error fetching platform insights: #{e.message}"
    Rails.logger.error "[Dashboard API] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    respond_to do |format|
      format.html { render plain: "Error loading insights", status: 500 }
      format.json { render json: { error: "Failed to fetch insights" }, status: 500 }
    end
  end
  
  # GET /api/v1/dashboard/live_subscribers
  # Returns live subscriber count with velocity and daily changes
  def live_subscribers
    # Get user's active YouTube subscriptions
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')

    if subscriptions.empty?
      return render json: { 
        success: true, 
        loading: false, 
        ready: true, 
        subscribers: {
          total: 0,
          daily_gain: 0,
          daily_loss: 0,
          hourly_velocity: 0.0,
          last_update: nil
        },
        timestamp: Time.current.iso8601 
      }
    end

    # Check if we have any metrics (data is ready)
    has_metrics = YoutubeDailyMetric.joins(:subscription)
                                    .where(subscriptions: { id: subscriptions.pluck(:id) })
                                    .exists?

    if !has_metrics
      # No data yet - still syncing
      return render json: {
        success: true,
        loading: true,
        ready: false,
        subscribers: {
          total: 0,
          daily_gain: 0,
          daily_loss: 0,
          hourly_velocity: 0.0,
          last_update: nil
        },
        message: "Data still syncing - subscribers will update once initial sync completes",
        timestamp: Time.current.iso8601
      }
    end

    # Calculate live subscriber metrics
    subscriber_data = calculate_live_subscriber_data(subscriptions)

    render json: {
      success: true,
      loading: false,
      ready: true,
      subscribers: subscriber_data,
      timestamp: Time.current.iso8601
    }
  rescue => e
    Rails.logger.error "[Dashboard API] ❌ Error fetching live subscribers: #{e.message}"
    Rails.logger.error "[Dashboard API] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    render json: { 
      success: false, 
      error: "Failed to fetch live subscribers" 
    }, status: 500
  end

  # POST /api/v1/dashboard/update_subscriber_count
  # Update subscriber count manually with YouTube rounding validation
  def update_subscriber_count
    subscription_id = params[:subscription_id].to_i
    new_count = params[:subscriber_count].to_i
    
    # Find subscription
    subscription = current_user.subscriptions.find_by(id: subscription_id, platform: 'youtube')
    
    if !subscription
      return render json: { success: false, error: 'Subscription not found' }, status: 404
    end
    
    # Validate new count
    current_count = subscription.current_subscriber_count || 0
    validation = validate_youtube_subscriber_count(current_count, new_count)
    
    if !validation[:valid]
      return render json: { 
        success: false, 
        error: validation[:message],
        min_valid: validation[:min_valid],
        max_valid: validation[:max_valid]
      }, status: 422
    end
    
    # Log the edit
    SubscriberEditLog.create!(
      subscription: subscription,
      user: current_user,
      old_count: current_count,
      new_count: new_count,
      reason: 'manual_edit',
      notes: "User manually updated subscriber count from #{current_count} to #{new_count}"
    )
    
    # Update subscription
    subscription.update!(
      current_subscriber_count: new_count,
      manual_subscriber_override: true,
      manual_subscriber_override_at: Time.current,
      manual_override_count: new_count
    )
    
    Rails.logger.info "[Dashboard API] ✏️ User #{current_user.id} manually updated subscription #{subscription_id} count: #{current_count} → #{new_count}"
    
    render json: {
      success: true,
      subscriber_count: new_count,
      manually_set: true,
      message: 'Subscriber count updated successfully',
      timestamp: Time.current.iso8601
    }
  rescue => e
    Rails.logger.error "[Dashboard API] ❌ Error updating subscriber count: #{e.message}"
    render json: { success: false, error: e.message }, status: 500
  end

    # POST /api/v1/dashboard/trigger_refresh
  def trigger_refresh
    DashboardOrchestrationService.new(current_user).trigger_full_refresh(immediate: true)
    
    render json: { 
      status: 'success', 
      message: 'Dashboard refresh triggered',
      timestamp: Time.current.iso8601
    }
  rescue => e
    Rails.logger.error "[Dashboard API] ❌ Error triggering refresh: #{e.message}"
    Rails.logger.error "[Dashboard API] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    render json: { 
      error: "Failed to trigger refresh",
      message: e.message,
      timestamp: Time.current.iso8601
    }, status: 500
  end
      
      private
      
  def render_top_videos_html
    # Get filtered top videos (reuse existing logic)
    @filtered_top_videos = get_filtered_top_videos
    
    render partial: 'shared/top_videos_list', 
           locals: { videos: @filtered_top_videos },
           layout: false
  end

  def render_top_videos_json
    @filtered_top_videos = get_filtered_top_videos

    render json: {
      videos: @filtered_top_videos,
      count: @filtered_top_videos.size,
      timestamp: Time.current.iso8601
    }
  end

  def render_top_videos_html_with_data(data)
    videos = data[:videos] || []
    render partial: 'shared/top_videos_list',
           locals: { videos: videos },
           layout: false
  end

  def compute_top_videos_with_cache(subscriptions)
    # Only block if subscription is VERY new (under 2 minutes) AND jobs are actively running
    is_very_new = subscriptions.any? { |s| s.created_at > 2.minutes.ago }
    jobs_running = current_user.youtube_jobs_running?

    if is_very_new && jobs_running
      Rails.logger.info "[TopVideos::API] 🚫 Brand new subscription still syncing - not ready"
      ReadyCache.not_ready!("Data still syncing for new subscriptions")
    end

    # Get top videos by view gains in last 28 days from YouTube Analytics API
    formatted_videos = []
    
    subscriptions.each do |subscription|
      next unless subscription.platform == 'youtube'
      
      begin
        service = YoutubeService.new(subscription)
        next unless service.analytics_api_available?
        
        # Fetch top videos by views gained in last 28 days
        start_date = 28.days.ago.strftime('%Y-%m-%d')
        end_date = Date.current.strftime('%Y-%m-%d')
        
        top_videos_data = service.get_top_videos_analytics(
          subscription.channel_id,
          start_date,
          end_date
        )
        
        # Match with stored video records to get titles, thumbnails, etc.
        top_videos_data.each do |video_data|
          video = YoutubeVideo.find_by(
            subscription_id: subscription.id,
            video_id: video_data[:video_id]
          )
          
          if video
            formatted_videos << {
              title: video.title,
              thumbnail_url: video.thumbnail_url,
              link: "https://youtube.com/watch?v=#{video.video_id}",
              view_gains_28d: video_data[:views], # Views gained in last 28 days!
              creator_name: subscription.account_name || 'Unknown'
            }
          end
        end
        
      rescue => e
        Rails.logger.error "[TopVideos::API] ❌ Error fetching analytics for subscription #{subscription.id}: #{e.message}"
        # Continue to next subscription instead of failing completely
      end
    end
    
    # Sort by view gains and limit to top 10
    formatted_videos = formatted_videos.sort_by { |v| -v[:view_gains_28d] }.take(10)

    # Data is always ready once jobs have run and we have subscription data
    # Even if there are 0 videos, that's a valid result (channel might be inactive)
    has_signal = formatted_videos.any? { |v| v[:view_gains_28d] > 0 }
    ready = true  # Always ready if we got here (jobs completed, subscription exists)
    
    Rails.logger.info "[TopVideos::API] 📊 Ready check - has_signal: #{has_signal}, ready: #{ready}, videos: #{formatted_videos.size}"
    
    {
      success: true,
      loading: false,
      ready: ready,
      videos: formatted_videos,
      count: formatted_videos.size,
      timestamp: Time.current.iso8601
    }
  end

  def render_platform_insights_html
    # Set up platform stats (reuse existing logic from PagesController)
    setup_platform_insights_data
    
    # FIXED: Use the same service method that works in PagesController
    if @platform == 'all'
      puts "🔴 API DEBUG: Calling service for multi-channel data"
      @chart_data_with_estimates = YoutubeDailyMetricsService.get_period_with_estimates(current_user, 28, 'all')
      puts "🔴 API DEBUG: Service returned #{@chart_data_with_estimates.class} with keys: #{@chart_data_with_estimates.keys if @chart_data_with_estimates.is_a?(Hash)}"
    end
    
    render partial: 'shared/platform_insights_content',
           locals: {
             platform: @platform,
             platform_stats: @platform_stats,
             filtered_platform_stats: @platform_stats,
             stats: @stats,
             analytics_data: @analytics_data,
             time_window: @selected_time_window,
             chart_data_with_estimates: @chart_data_with_estimates
           },
           layout: false
  end

  def render_platform_insights_json
    setup_platform_insights_data
    
    render json: {
      platform: @platform,
      insights: @platform_stats,
      timestamp: Time.current.iso8601
    }
  end

  def get_filtered_top_videos
    # Get user's active subscriptions
    subscriptions = current_user.subscriptions.active
    
    return [] if subscriptions.empty?
    
    # Get top videos from the last 28 days
    videos = YoutubeVideo.joins(:subscription)
                         .where(subscriptions: { id: subscriptions.pluck(:id) })
                         .where('published_at >= ?', 28.days.ago)
                         .order(view_count: :desc)
                         .limit(10)
    
    # Format videos for display
    videos.map do |video|
      {
        title: video.title,
        thumbnail_url: video.thumbnail_url,
        link: "https://youtube.com/watch?v=#{video.video_id}",
        view_gains_28d: video.view_count || 0,
        creator_name: video.subscription.account_name || 'Unknown'
      }
    end
  end

  def setup_platform_insights_data
    # Set time window
    @selected_time_window = params[:time_window] || '28'
    @range_key = @selected_time_window
    
    # Initialize platform stats
    @platform_stats = {}
    @stats = {}
    @analytics_data = {}
    
    # Get user's subscriptions
    subscriptions = current_user.subscriptions.active
    
    if subscriptions.any?
      # Calculate platform stats for each platform
      subscriptions.group_by(&:platform).each do |platform, platform_subs|
        @platform_stats[platform] = calculate_platform_metrics(platform_subs)
      end
      
      # Calculate overall stats
      @stats = calculate_overall_metrics(subscriptions)
    end
  end

  def calculate_platform_metrics(subscriptions)
    # Calculate basic metrics for the platform
        total_views = 0
    total_subscribers = 0
        total_revenue = 0
    total_watch_time = 0
    
    subscriptions.each do |subscription|
      # Get recent metrics
      recent_metrics = case subscription.platform
                      when 'youtube'
                        subscription.youtube_daily_metrics
                                   .where('analytics_date >= ?', @selected_time_window.to_i.days.ago)
                      else
                        []
                      end
      
      total_views += recent_metrics.sum(:views) || 0
      total_subscribers += subscription.current_subscriber_count || 0
      total_watch_time += recent_metrics.sum(:watch_time_hours) || 0
      total_revenue += recent_metrics.sum(:revenue) || 0
    end
    
    {
      views: total_views,
      followers: total_subscribers,
      revenue: total_revenue,
      watch_time_hours: total_watch_time,
      realtime_enabled: true
    }
  end

  def calculate_overall_metrics(subscriptions)
    # Sum across all platforms
    total_views = 0
    total_followers = 0
    total_revenue = 0
    total_watch_time = 0
    
    @platform_stats.each do |platform, stats|
      total_views += stats[:views] || 0
      total_followers += stats[:followers] || 0
      total_revenue += stats[:revenue] || 0
      total_watch_time += stats[:watch_time_hours] || 0
    end
    
    {
      views: total_views,
      followers: total_followers,
      revenue: total_revenue,
      watch_time_hours: total_watch_time,
      realtime_enabled: subscriptions.any?
    }
  end

  # Validate YouTube subscriber count using rounding rules
  def validate_youtube_subscriber_count(current_count, new_count)
    # YouTube rounding rules
    if current_count < 1000
      precision = 1
      rounded = current_count
    elsif current_count < 10000
      precision = 10
      rounded = (current_count / 10) * 10
    elsif current_count < 100000
      precision = 100
      rounded = (current_count / 100) * 100
    elsif current_count < 1000000
      precision = 1000
      rounded = (current_count / 1000) * 1000
    else
      precision = 10000
      rounded = (current_count / 10000) * 10000
    end
    
    min_valid = rounded
    max_valid = rounded + precision - 1
    
    # Check if new count is in valid range
    if new_count < min_valid || new_count > max_valid
      display_format = if current_count < 1000
        current_count.to_s
      elsif current_count < 10000
        "#{(rounded / 1000.0).round(2)}K"
      elsif current_count < 100000
        "#{(rounded / 1000.0).round(1)}K"
      elsif current_count < 1000000
        "#{rounded / 1000}K"
      else
        "#{(rounded / 1000000.0).round(2)}M"
      end
      
      return {
        valid: false,
        message: "New count must be between #{min_valid.to_s(:delimited)} and #{max_valid.to_s(:delimited)} (YouTube displays as #{display_format})",
        min_valid: min_valid,
        max_valid: max_valid
      }
    end
    
    { valid: true, min_valid: min_valid, max_valid: max_valid }
  end

  # Calculate live subscriber metrics from YouTube subscriptions
  def calculate_live_subscriber_data(subscriptions)
    Rails.logger.info "[Dashboard API] 🔴 Calculating live subscriber metrics for #{subscriptions.count} subscriptions"
    
    total_subscribers = 0
    total_daily_gain = 0
    total_daily_loss = 0
    total_velocity = 0.0
    velocity_count = 0
    last_update = nil
    
    subscriptions.each do |subscription|
      # Get live subscriber data from the subscription
      current_count = subscription.current_subscriber_count || 0
      daily_gain = subscription.daily_subscriber_gain || 0
      daily_loss = subscription.daily_subscriber_loss || 0
      velocity = subscription.hourly_subscriber_velocity || 0.0
      
      total_subscribers += current_count
      total_daily_gain += daily_gain
      total_daily_loss += daily_loss
      
      # Calculate average velocity across channels
      if velocity != 0
        total_velocity += velocity
        velocity_count += 1
      end
      
      # Track most recent update time
      if subscription.subscriber_count_updated_at
        last_update = [last_update, subscription.subscriber_count_updated_at].compact.max
      end
      
      Rails.logger.info "[Dashboard API] 🔴   #{subscription.account_name}: #{current_count} subs (+#{daily_gain}/-#{daily_loss} today, #{velocity}/hr)"
    end
    
    # Calculate average velocity
    avg_velocity = velocity_count > 0 ? (total_velocity / velocity_count).round(2) : 0.0
    
    Rails.logger.info "[Dashboard API] 🔴 Total live subscribers: #{total_subscribers} (+#{total_daily_gain}/-#{total_daily_loss} today, #{avg_velocity}/hr avg)"
    
    {
      total: total_subscribers,
      daily_gain: total_daily_gain,
      daily_loss: total_daily_loss,
      hourly_velocity: avg_velocity,
      last_update: last_update
    }
  end
end