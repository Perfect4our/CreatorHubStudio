class Api::V1::DashboardController < ApplicationController
      before_action :authenticate_user!
      
    # GET /api/v1/dashboard/top_videos
  def top_videos
    respond_to do |format|
      format.html { render_top_videos_html }
      format.json { render_top_videos_json }
    end
  rescue => e
    Rails.logger.error "[Dashboard API] ❌ Error fetching top videos: #{e.message}"
    Rails.logger.error "[Dashboard API] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    respond_to do |format|
      format.html { render plain: "Error loading videos", status: 500 }
      format.json { render json: { error: "Failed to fetch videos" }, status: 500 }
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

  def render_platform_insights_html
    # Set up platform stats (reuse existing logic from PagesController)
    setup_platform_insights_data
    
    render partial: 'shared/platform_insights_content',
           locals: {
             platform: @platform,
             platform_stats: @platform_stats,
             filtered_platform_stats: @platform_stats,
             stats: @stats,
             analytics_data: @analytics_data,
             time_window: @selected_time_window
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
end