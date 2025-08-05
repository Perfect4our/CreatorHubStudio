require 'ostruct'
class PagesController < ApplicationController
  include DemoDataUtils
  include PagesHelper
  helper_method :demo_mode?
  
  # Define allowed date ranges for dashboard filters (YouTube Studio style)
  # YouTube Studio shows yesterday through X days before that (not including today)
  DATE_RANGES = {
    last_7:    7.days.ago.to_date..1.day.ago.to_date,
    last_28:   28.days.ago.to_date..1.day.ago.to_date,
    last_90:   90.days.ago.to_date..1.day.ago.to_date,
    last_365:  365.days.ago.to_date..1.day.ago.to_date,
    y2025:     Date.new(2025,1,1)..Date.today,
    y2024:     Date.new(2024,1,1)..Date.new(2024,12,31)
  }.freeze

  before_action :inject_demo_data, if: -> { demo_mode? }
  before_action :authenticate_user!, except: [:home, :privacy, :terms, :posthog_test, :button_test]
  # Set the date range filters for dashboard
  before_action :set_date_range, only: :dashboard
  
  def home
    if user_signed_in?
      platform_param = determine_default_platform
      redirect_to dashboard_path(period: 'last_28', platform: platform_param)
    end
  end

  def dashboard
    if user_signed_in?
      # Force re-auth for YouTube if missing analytics scope
      yt_sub = current_user.subscriptions.active.find_by(platform: 'youtube')
      if yt_sub&.missing_youtube_analytics_scope?
        redirect_to auth_youtube_path(analytics: 'true'), allow_other_host: true
        return
      end

      # Redirect to proper URL with default parameters if none provided
      if params[:period].blank? && params[:platform].blank?
        platform_param = determine_default_platform
        redirect_to dashboard_path(period: 'last_28', platform: platform_param)
        return
      end

      load_dashboard_data
    else
      redirect_to new_user_session_path, alert: 'Please sign in to access your dashboard.'
    end
  end

  # AJAX endpoint for loading heavy analytics data
  def load_analytics_data
    return head :unauthorized unless user_signed_in?
    
    @subscriptions = current_user.subscriptions.active
    platform = params[:platform]
    
    if platform.present?
      subscription = @subscriptions.find_by(platform: platform)
      return render json: { error: 'Platform not found' }, status: 404 unless subscription
      
      analytics_data = Rails.cache.fetch("analytics_data_#{current_user.id}_#{platform}", expires_in: 10.minutes) do
        load_platform_analytics(subscription)
      end
      
      render json: analytics_data
    else
      render json: { error: 'Platform parameter required' }, status: 400
    end
  end

  # AJAX endpoint for loading yearly history
  def load_yearly_history
    return head :unauthorized unless user_signed_in?
    
    @subscriptions = current_user.subscriptions.active
    platform = params[:platform]
    
    yearly_data = Rails.cache.fetch("yearly_history_#{current_user.id}_#{platform}", expires_in: 30.minutes) do
      calculate_yearly_history(platform)
    end
    
    render json: yearly_data
  end

  def privacy
    # Privacy policy page - publicly accessible
  end

  def terms
    # Terms of service page - publicly accessible
  end

  def posthog_test
    # PostHog test page - accessible to signed-in users and visitors
  end

  def button_test
    # Test page for various button styles and interactions
  end

  def demo_live_data
    # API endpoint for live demo data updates
    if demo_mode?
      render json: {
        live_subscribers: generate_live_subscriber_count,
        platform_stats: generate_demo_platform_stats,
        hourly_views_48h: generate_demo_48h_hourly_views,
        insight: generate_demo_insights,
        timestamp: Time.current.to_i
      }
    else
      render json: { error: 'Demo mode not enabled' }, status: 403
    end
  end

  def revenue
    # Revenue page - placeholder for future revenue tracking features
    @page_title = "Revenue"
    @revenue_enabled = false # Feature flag for future revenue tracking
  end

  private

  # Determine the default platform parameter for URL redirects with smart reasoning
  def determine_default_platform
    # 1. FIRST-TIME VISITS / NEW CONNECTIONS → Always go to All Platforms
    # Check if this is a fresh connection (from OAuth callback or first dashboard visit)
    if is_fresh_connection?
      Rails.logger.info "🆕 Fresh connection detected - directing to All Platforms dashboard"
      session[:last_dashboard_platform] = ''  # Reset session
      return ''
    end
    
    # 2. RETURN VISITS → Remember their last platform preference
    # If user was on a specific platform before, return them there
    if session[:last_dashboard_platform].present?
      platform = session[:last_dashboard_platform].to_s
      # Ensure session value is valid
      valid_platforms = ['', 'youtube', 'tiktok']
      if valid_platforms.include?(platform)
        Rails.logger.info "🔄 Return visit - restoring platform: #{platform}"
        return platform
      else
        Rails.logger.warn "🚨 Invalid session platform: #{platform}, resetting to default"
        session[:last_dashboard_platform] = ''
      end
    end
    
    # 3. CONTEXT CLUES → Coming from platform-specific pages
    if request.referer&.include?('platform=youtube') || request.referer&.include?('/youtube')
      session[:last_dashboard_platform] = 'youtube'
      return 'youtube'
    end
    
    # 4. DEFAULT → All Platforms for ambiguous cases
    Rails.logger.info "🌐 Default routing - directing to All Platforms dashboard"
    session[:last_dashboard_platform] = ''
    ''
  end
  
  # Detect if this is a fresh connection (new account, reconnection, etc.)
  def is_fresh_connection?
    # Check various indicators of fresh connections
    referrer = request.referer
    
    # Coming from OAuth callback URLs
    return true if referrer&.include?('/auth/') || referrer&.include?('/callback')
    
    # Coming from settings/accounts connection page
    return true if referrer&.include?('/settings') || referrer&.include?('/subscriptions')
    
    # First visit to dashboard (no session history)
    return true if session[:last_dashboard_platform].nil?
    
    # User just connected a new platform (check recent subscriptions)
    recent_connection = current_user.subscriptions.where('created_at > ?', 5.minutes.ago).exists?
    return true if recent_connection
    
    false
  end

  def demo_recent_views_48hr(trackings = nil)
    now = Time.current
    (0..47).map do |i|
      hour = now - i.hours
      {
        timestamp: hour.beginning_of_hour.to_i,
        views: (Math.sin(i / 6.0) * 100 + rand(80..150)).round
      }
    end.reverse
  end

  # Inject synthetic demo KPIs and 48h points when in demo mode
  def inject_demo_data
    kpis = generate_demo_kpis
    @demo_views28      = kpis[:views]
    @demo_watch28      = kpis[:watch_hours]
    @demo_subs28       = kpis[:subscribers]
    @demo_rev28        = kpis[:revenue]
    @recent_views_48hr = generate_demo_48h_points
    
    # Enhanced demo data for live features
    @live_subscribers = generate_live_subscriber_count
    @hourly_views_48h = generate_demo_48h_hourly_views
    @platform_stats = generate_demo_platform_stats
    @demo_insight = generate_demo_insights
    
    # Calculate totals for 48-hour summary
    @total_views_48hr = @hourly_views_48h[:data].sum
    @total_watch_time = (@total_views_48hr * 0.1).round(1) # Estimated watch time
    @subscriber_gain = rand(15..45) # New subscribers in 48h
  end
  
  def load_dashboard_data
    @subscriptions = current_user.subscriptions.active.includes(:daily_stats, :daily_view_trackings)
    # Demo override for demo user: dynamic KPIs and chart points
    if demo_mode?
      @kpi          = demo_kpis_for(@range_key, @range_start, @range_end)
      @chart_points = demo_views_between(@range_start, @range_end)
      return
    end
    # Sanitize platform parameter - only allow valid platform names
    raw_platform = params[:platform].to_s.strip.downcase
    valid_platforms = ['', 'youtube', 'tiktok', 'all']
    
    # Debug logging for invalid platform parameters
    if !valid_platforms.include?(raw_platform) && raw_platform.present?
      Rails.logger.warn "🚨 Invalid platform parameter received: '#{params[:platform]}' (#{params[:platform].class})"
      Rails.logger.warn "🚨 Request URL: #{request.url}"
      Rails.logger.warn "🚨 Referer: #{request.referer}"
    end
    
    @selected_platform = if valid_platforms.include?(raw_platform)
                          raw_platform == 'all' ? '' : raw_platform
                        else
                          'youtube'  # Default fallback
                        end
    
    @selected_time_window = params[:time_window] || params[:period] || '28'
    @has_permanent_access = current_user.has_permanent_subscription?
    
    # Remember the current platform in session for smart routing
    session[:last_dashboard_platform] = @selected_platform || ''
    
    # Guard: Only allow 'custom' if both dates are present
    if @selected_time_window == 'custom'
      if params[:start_date].blank? || params[:end_date].blank?
        @selected_time_window = '28'
      else
        # Accept both param names for back-compat
        start_param = params[:start_date] || params[:start]
        end_param   = params[:end_date]   || params[:end]
        @start_date = Date.parse(start_param) rescue 30.days.ago.to_date
        @end_date   = Date.parse(end_param)   rescue Date.current
      end
    end
    
    # Filter subscriptions by platform if specified
    if @selected_platform.present?
      @subscriptions = @subscriptions.where(platform: @selected_platform)
    end
    
    # Channel filtering support
    channel_param = params[:channel]
    
    if channel_param == 'all' || channel_param.blank?
      @channel_ids = current_user.subscriptions.active.pluck(:id)
      @selected_channel = 'all'
    else
      @channel_ids = [channel_param.to_i]
      @selected_channel = channel_param.to_i
      
      # Find the selected subscription for display
      @selected_subscription = current_user.subscriptions.find_by(id: @selected_channel)
    end
    
    Rails.logger.info "🎯 Dashboard filtering - Channel param: #{channel_param}, Channel IDs: #{@channel_ids}"
    
    # Filter subscriptions by the selected channel(s)
    @subscriptions = @subscriptions.where(id: @channel_ids)
    
    # Get all user channels for the dropdown
    @all_user_channels = current_user.subscriptions.active.order(:account_name)
    
    if @subscriptions.any? || @has_permanent_access
      # Fetch the latest YouTube summary if available
      @youtube_summary = current_user.youtube_summaries.order(fetched_at: :desc).first

      # Quick cache check for basic stats (1 minute cache)
      cache_key = "dashboard_quick_stats_#{current_user.id}_#{@selected_platform}_#{@selected_time_window}"
      @stats = Rails.cache.fetch(cache_key, expires_in: 1.minute) do
        calculate_quick_stats
      end
      
      # Quick platform stats (30 second cache)
      platform_cache_key = "dashboard_platform_stats_#{current_user.id}_#{@selected_platform}"
      @platform_stats = Rails.cache.fetch(platform_cache_key, expires_in: 30.seconds) do
        calculate_platform_stats
      end
      
      # Chart data (5 minute cache since it's more expensive)
      chart_cache_key = "dashboard_chart_data_#{current_user.id}_#{@selected_platform}_#{@selected_time_window}_#{@start_date}_#{@end_date}"
      cached_chart_data = Rails.cache.fetch(chart_cache_key, expires_in: 5.minutes) do
        calculate_chart_data
      end
      
      @chart_data = cached_chart_data[:chart_data]
      @chart_labels = cached_chart_data[:chart_labels]
      @platform_data = cached_chart_data[:platform_data]
      
      # Videos (2 minute cache)
      videos_cache_key = "dashboard_videos_#{current_user.id}_#{@selected_platform}"
      @platform_videos = Rails.cache.fetch(videos_cache_key, expires_in: 2.minutes) do
        calculate_platform_videos
      end
      
      @videos = @platform_videos['tiktok'] || []
      
      # Initialize analytics data as empty - will be loaded via AJAX if needed
      @analytics_data = {}
      
      # Skip heavy yearly history calculation - will be loaded via AJAX
      @yearly_history = {}
      
      # Enqueue initial jobs for subscriptions that need them (ONCE per subscription)
      @subscriptions.each do |subscription|
        if subscription.platform == 'youtube' && subscription.needs_initial_jobs?
          Rails.logger.info "[Dashboard] 🚀 Enqueueing initial jobs for subscription #{subscription.id} (#{subscription.account_name})"
          
          begin
            # Enqueue all background jobs for this subscription
            FetchYoutubeAnalyticsJob.perform_async(subscription.id)
            FetchYoutubeVideosJob.perform_async(subscription.id)
            YoutubeViewSnapshotJob.perform_async(current_user.id)
            GenerateDailyViewTrackingJob.perform_in(30.seconds, subscription.id)
            
            # Mark jobs as enqueued to prevent duplicates
            subscription.mark_initial_jobs_enqueued!
            
            Rails.logger.info "[Dashboard] ✅ Successfully enqueued initial jobs for subscription #{subscription.id}"
          rescue => e
            Rails.logger.error "[Dashboard] ❌ Failed to enqueue jobs for subscription #{subscription.id}: #{e.message}"
          end
        end
      end

      # Build KPI summary with NEW loading state detection
      begin
        # Use the SAME data source as the chart for consistency
        if @selected_platform.blank? || @selected_platform == 'youtube'
          subscription_ids = @subscriptions.pluck(:id)
          
          Rails.logger.info "[Dashboard] 📊 Calculating KPIs for subscriptions: #{subscription_ids}"
          Rails.logger.info "[Dashboard] 📊 Date range: #{@range_start} to #{@range_end}"
          
          if subscription_ids.any?
            # Use the SAME logic as chart calculation for consistency
            total_views = 0
            total_watch_hours = 0
            total_subs = 0
            total_revenue = 0
            
            @subscriptions.each do |subscription|
              # Try daily_view_trackings first (same as chart)
              view_trackings = subscription.daily_view_trackings
                                          .where(tracked_date: @range_start..@range_end)
                                          .order(:tracked_date)
              
              if view_trackings.any?
                Rails.logger.info "[Dashboard] 📊 Using daily_view_trackings for subscription #{subscription.id}: #{view_trackings.count} records"
                
                # Sum the daily gains to get total for period (same as chart)
                period_views = view_trackings.sum(&:daily_view_gain) || 0
                period_subs = view_trackings.sum(&:daily_subscriber_gain) || 0
                period_revenue = view_trackings.sum { |t| t.estimated_revenue&.to_f || 0 }
                
                total_views += period_views
                total_subs += period_subs
                total_revenue += period_revenue
                
                # Estimate watch time from views (YouTube avg ~4 minutes per view)
                total_watch_hours += (period_views * 4.0 / 60.0)
                
                Rails.logger.info "[Dashboard] 📊   Subscription #{subscription.id}: +#{period_views} views, +#{period_subs} subs, +$#{period_revenue.round(2)} revenue"
              else
                # Fallback to daily_stats (same as chart)
                Rails.logger.info "[Dashboard] 📊 Fallback to daily_stats for subscription #{subscription.id}"
                daily_stats = subscription.daily_stats
                                           .where(date: @range_start..@range_end)
                                           .order(:date)
                
                if daily_stats.any?
                  # Calculate period gains from first to last stat
                  first_stat = daily_stats.first
                  last_stat = daily_stats.last
                  
                  period_views = (last_stat.views || 0) - (first_stat.views || 0)
                  period_subs = (last_stat.followers || 0) - (first_stat.followers || 0)
                  period_revenue = daily_stats.sum { |s| s.revenue&.to_f || 0 }
                  
                  total_views += [period_views, 0].max  # Don't count negative view changes
                  total_subs += period_subs
                  total_revenue += period_revenue
                  
                  # Estimate watch time from view gains
                  total_watch_hours += ([period_views, 0].max * 4.0 / 60.0)
                  
                  Rails.logger.info "[Dashboard] 📊   Subscription #{subscription.id} (fallback): +#{period_views} views, +#{period_subs} subs, +$#{period_revenue.round(2)} revenue"
                end
              end
            end
            
            # NEW loading state calculation per architecture
            has_data = total_views > 0 || total_subs.abs > 0 || total_revenue > 0
            jobs_running = current_user.youtube_jobs_running?
            any_subscription_needs_jobs = @subscriptions.any?(&:needs_initial_jobs?)
            
            @metrics_loading = (!has_data && @subscriptions.any? && (jobs_running || any_subscription_needs_jobs))
            
            Rails.logger.info "[Dashboard] 📊 Loading State Analysis:"
            Rails.logger.info "[Dashboard]   has_data=#{has_data}"
            Rails.logger.info "[Dashboard]   jobs_running=#{jobs_running}"
            Rails.logger.info "[Dashboard]   any_subscription_needs_jobs=#{any_subscription_needs_jobs}"
            Rails.logger.info "[Dashboard]   @metrics_loading=#{@metrics_loading}"
            Rails.logger.info "[Dashboard] 📊 Final KPI Results:"
            Rails.logger.info "[Dashboard]   total_views=#{total_views}"
            Rails.logger.info "[Dashboard]   total_watch_hours=#{total_watch_hours.round(2)}"
            Rails.logger.info "[Dashboard]   total_subs=#{total_subs}"
            Rails.logger.info "[Dashboard]   total_revenue=#{total_revenue.round(2)}"
            Rails.logger.info "[Dashboard]   has_data=#{has_data}"
            Rails.logger.info "[Dashboard]   jobs_running=#{jobs_running}"
            Rails.logger.info "[Dashboard]   metrics_loading=#{@metrics_loading}"
            
            @kpi = {
              views:       total_views.to_i,
              watch_hours: total_watch_hours.round(1),
              subs:        total_subs.to_i,
              revenue:     total_revenue.round(2)
            }
          else
            # No YouTube subscriptions - not loading
            @metrics_loading = false
            @kpi = { views: 0, watch_hours: 0, subs: 0, revenue: 0 }
            Rails.logger.info "[Dashboard] 📊 No YouTube subscriptions - showing empty state"
          end
        else
          # Non-YouTube platforms - use existing chart data logic
          @metrics_loading = false
          
          if @selected_platform.present? && @chart_data[@selected_platform]
            data = @chart_data[@selected_platform]
            total_views = data[:views].sum
            total_subs  = data[:followers].sum
            total_revenue = data[:revenue].sum
          else
            total_views = @chart_data.values.sum { |d| d[:views].sum }
            total_subs  = @chart_data.values.sum { |d| d[:followers].sum }
            total_revenue = @chart_data.values.sum { |d| d[:revenue].sum }
          end
          
          @kpi = {
            views:       total_views.to_i,
            watch_hours: 0,
            subs:        total_subs.to_i,
            revenue:     total_revenue.to_f.round(2)
          }
          
          Rails.logger.info "[Dashboard] 📊 Non-YouTube platform: #{@selected_platform}, metrics_loading=#{@metrics_loading}"
        end
        
      rescue => e
        Rails.logger.error "[Dashboard] ❌ Error calculating KPIs: #{e.class.name} - #{e.message}"
        Rails.logger.error "[Dashboard] ❌ Backtrace: #{e.backtrace.first(5).join('\n')}"
        
        # Fallback to loading state on error
        @metrics_loading = current_user.youtube_jobs_running?
        @kpi = { views: 0, watch_hours: 0, subs: 0, revenue: 0 }
      end
    else
      # No subscriptions yet
      @stats = { views: 0, followers: 0, revenue: 0, combined_followers: 0, recent_views_48hr: {}, realtime_enabled: false }
      @kpi = nil
      @platform_stats = {}
      @chart_data = {}
      @chart_labels = []
      @platform_data = {}
      @platform_videos = {}
      @videos = []
      @yearly_history = {}
      @analytics_data = {}
      @youtube_summary = nil
    end
  end
  
  # Demo dashboard loader for user 1
  def load_demo_dashboard_data
    # Static demo summary metrics
    @views_28       = 100_000
    @watch_time     = '820h'
    @subs_28        = 1452
    @revenue        = 875.23
    # Static platform breakdown
    @platform_stats = [
      { name: 'YouTube', views: 78_000, followers: 1200 },
      { name: 'TikTok', views: 18_000, followers: 210 },
      { name: 'Instagram', views: 4_200, followers: 42 }
    ]
    # Static 48-hour views
    @recent_views_48hr = [
      { time: 48.hours.ago.strftime('%Y-%m-%d %H:%M'), views: 1200 },
      { time: 24.hours.ago.strftime('%Y-%m-%d %H:%M'), views: 2100 },
      { time: Time.current.strftime('%Y-%m-%d %H:%M'), views: 900 }
    ]
  end

  # Only demo user matches this static demo mode
  def demo_user?
    current_user&.email == 'creatorhub@demo.com'
  end
  
  def calculate_quick_stats
    # Calculate stats based on the selected time window
    
    # Determine date range
      case @selected_time_window
      when 'custom'
        start_date = @start_date
        end_date = @end_date
      when '2025'
        start_date = Date.new(2025, 1, 1)
        end_date = [Date.new(2025, 12, 31), Date.current].min
      when '2024'
        start_date = Date.new(2024, 1, 1)
        end_date = Date.new(2024, 12, 31)
      else
        @time_window_days = @selected_time_window.to_i
        start_date = @time_window_days.days.ago.to_date
        end_date = 1.day.ago.to_date  # YouTube Studio style: yesterday is the last day shown
      end
      
    if @selected_platform.present?
      subscription = @subscriptions.first
      
      # Get data for the time window
      view_trackings = subscription&.daily_view_trackings
                                  &.where(tracked_date: start_date..end_date)
                                  &.order(:tracked_date)
      
      if view_trackings&.any?
        # Use the latest entry for current totals
        latest_tracking = view_trackings.last
        {
          views: latest_tracking.total_views || 0,
          followers: latest_tracking.total_subscribers || 0,
          revenue: latest_tracking.estimated_revenue&.to_f || 0,
          combined_followers: latest_tracking.total_subscribers || 0,
          recent_views_48hr: {},
          realtime_enabled: subscription&.enable_realtime || false
        }
      else
        # Fall back to daily stats for the time window
        daily_stats = subscription&.daily_stats
                                 &.where(date: start_date..end_date)
                                 &.order(:date)
        
        if daily_stats&.any?
          latest_stat = daily_stats.last
          {
            views: latest_stat.views || 0,
            followers: latest_stat.followers || 0,
            revenue: latest_stat.revenue || 0,
            combined_followers: latest_stat.followers || 0,
            recent_views_48hr: {},
            realtime_enabled: subscription&.enable_realtime || false
          }
        else
          { views: 0, followers: 0, revenue: 0, combined_followers: 0, recent_views_48hr: {}, realtime_enabled: false }
        end
      end
    else
      # Combined stats across all platforms for time window
      total_views = 0
      total_followers = 0
      total_revenue = 0
      any_realtime = false
      
      @subscriptions.find_each do |subscription|
        # Get latest data within time window for each platform
        view_trackings = subscription.daily_view_trackings
                                    .where(tracked_date: start_date..end_date)
                                    .order(:tracked_date)
        
        if view_trackings.any?
          latest_tracking = view_trackings.last
          total_views += latest_tracking.total_views || 0
          total_followers += latest_tracking.total_subscribers || 0
          total_revenue += latest_tracking.estimated_revenue&.to_f || 0
        else
          # Fall back to daily stats
          daily_stats = subscription.daily_stats
                                   .where(date: start_date..end_date)
                                   .order(:date)
          
          if daily_stats.any?
            latest_stat = daily_stats.last
            total_views += latest_stat.views || 0
            total_followers += latest_stat.followers || 0
            total_revenue += latest_stat.revenue || 0
          end
        end
        
        any_realtime ||= subscription.enable_realtime
      end
      
      {
        views: total_views,
        followers: total_followers,
        revenue: total_revenue,
        combined_followers: total_followers,
        recent_views_48hr: {},
        realtime_enabled: any_realtime
      }
    end
  end
  
  def calculate_platform_stats
    platform_stats = {}
    
    @subscriptions.find_each do |subscription|
      platform = subscription.platform
      latest_tracking = subscription.daily_view_trackings.recent.first
      latest_stat = subscription.daily_stats.recent.first
      
      if latest_tracking
        platform_stats[platform] = {
          views: latest_tracking.total_views || 0,
          followers: latest_tracking.total_subscribers || 0,
          revenue: latest_tracking.estimated_revenue&.to_f || 0
        }
      elsif latest_stat
        platform_stats[platform] = {
          views: latest_stat.views || 0,
          followers: latest_stat.followers || 0,
          revenue: latest_stat.revenue || 0
        }
      else
        platform_stats[platform] = { views: 0, followers: 0, revenue: 0 }
      end
    end
    
    platform_stats
  end
  
  def calculate_chart_data
    # DEMO OVERRIDE when demo mode is enabled
    if demo_mode?
      Rails.logger.info "📊 Using demo analytics for demo mode (#{current_user.email})"
      # Support multiple YouTube subscriptions in demo mode
      subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
      demo_data = []
      if subscriptions.any?
        # Aggregate data across all YouTube channels for demo
        demo_data = DailyViewTracking.where(subscription_id: subscriptions.pluck(:id), platform: 'youtube')
          .where("tracked_date >= ?", 28.days.ago.to_date)
          .group(:tracked_date)
          .sum(:total_views)
          .sort_by { |date, _| date }
        
        Rails.logger.info "📊 Demo mode: aggregated data from #{subscriptions.count} YouTube channels"
      end
      chart_labels = demo_data.map { |row| row[0].strftime('%Y-%m-%d') }
      platform_views = demo_data.map { |row| row[1] || 0 }
      chart_data = {
        'youtube' => {
          dates: chart_labels,
          views: platform_views,
          followers: Array.new(chart_labels.length, 0),
          revenue: Array.new(chart_labels.length, 0)
        }
      }
      platform_data = {
        'youtube' => {
          has_tracking_data: true,
          total_views: platform_views.last || 0,
          total_subscribers: 0,
          chart_data: chart_data['youtube'],
          stats: {
            views: platform_views.last || 0,
            followers: 0,
            revenue: 0
          }
        }
      }
      return {
        chart_data: chart_data,
        chart_labels: chart_labels,
        platform_data: platform_data
      }
    end
    # Determine date range
    case @selected_time_window
    when 'custom'
      start_date = @start_date
      end_date = @end_date
    when '2025'
      start_date = Date.new(2025, 1, 1)
      end_date = [Date.new(2025, 12, 31), Date.current].min
    when '2024'
      start_date = Date.new(2024, 1, 1)
      end_date = Date.new(2024, 12, 31)
    else
      @time_window_days = @selected_time_window.to_i
      start_date = @time_window_days.days.ago.to_date
      end_date = 1.day.ago.to_date  # YouTube Studio style: yesterday is the last day shown
    end
    
    chart_labels = (start_date..end_date).map { |date| date.strftime('%Y-%m-%d') }
    chart_data = {}
    platform_data = {}
    
    @subscriptions.find_each do |subscription|
      platform = subscription.platform
      
      # Use daily view tracking data if available (more efficient single query)
      view_trackings = subscription.daily_view_trackings
                                  .where(tracked_date: start_date..end_date)
                                  .order(:tracked_date)
                                  .pluck(:tracked_date, :daily_view_gain, :daily_subscriber_gain, :estimated_revenue, :total_views, :total_subscribers)
      
      if view_trackings.any?
        # Process the data efficiently
        platform_views = view_trackings.map { |row| row[1] || 0 }
        platform_followers = view_trackings.map { |row| row[2] || 0 }
        platform_revenue = view_trackings.map { |row| row[3]&.to_f || 0 }
        
        # Get totals from last entry
        last_entry = view_trackings.last
        current_views = last_entry[4] || 0
        current_followers = last_entry[5] || 0
        current_revenue = last_entry[3]&.to_f || 0
        
        platform_data[platform] = {
          has_tracking_data: true,
          total_views: current_views,
          total_subscribers: current_followers
              }
            else
        # Fall back to daily stats (single efficient query)
        stats_data = subscription.daily_stats
                                .where(date: start_date..end_date)
                                .order(:date)
                                .pluck(:views, :followers, :revenue)
        
        platform_views = stats_data.map { |row| row[0] || 0 }
        platform_followers = stats_data.map { |row| row[1] || 0 }
        platform_revenue = stats_data.map { |row| row[2] || 0 }
        
        # Get current totals
        latest_stat = stats_data.last
        current_views = latest_stat&.first || 0
        current_followers = latest_stat&.second || 0
        current_revenue = latest_stat&.third || 0
        
        platform_data[platform] = {
          has_tracking_data: false
        }
      end
        
        # Fill in missing days with zeros
      if platform_views.length < chart_labels.length
        missing_days = chart_labels.length - platform_views.length
          platform_views = [0] * missing_days + platform_views
          platform_followers = [0] * missing_days + platform_followers
          platform_revenue = [0] * missing_days + platform_revenue
        end
        
      chart_data[platform] = {
        dates: chart_labels,
            views: platform_views,
            followers: platform_followers,
            revenue: platform_revenue
      }
      
      platform_data[platform].merge!({
        chart_data: chart_data[platform],
          stats: {
            views: current_views,
            followers: current_followers,
            revenue: current_revenue
          }
        })
    end
    
    {
      chart_data: chart_data,
      chart_labels: chart_labels,
      platform_data: platform_data
    }
  end
  
  def calculate_platform_videos
    platform_videos = {}
    
    @subscriptions.find_each do |subscription|
      platform = subscription.platform
      
      case platform
      when 'tiktok'
        # Use TikTok service for enhanced video data
        begin
          tiktok_service = TiktokService.new(subscription)
          tiktok_videos = tiktok_service.fetch_videos_with_analytics
          platform_videos[platform] = tiktok_videos.first(5).map do |video|
            {
              video_id: video[:video_id],
              title: video[:title],
              description: video[:description],
              view_count: video[:view_count],
              like_count: video[:like_count],
              comment_count: video[:comment_count],
              share_count: video[:share_count],
              created_at_tiktok: video[:created_at_tiktok],
              thumbnail_url: video[:thumbnail_url],
              platform: 'tiktok',
              source: 'api'
            }
          end
        rescue => e
          Rails.logger.error "Error fetching TikTok videos for dashboard: #{e.message}"
          # Fallback to database videos
          platform_videos[platform] = subscription.tik_tok_videos
                                                .order(created_at_tiktok: :desc)
                                                .limit(5)
                                                .to_a
        end
      when 'youtube'
        # Ensure YouTube videos are fetched and cached first
        if subscription.youtube_videos.none?
          Rails.logger.info "Dashboard: No cached YouTube videos found for subscription #{subscription.id}, fetching now"
          begin
            FetchYoutubeVideosJob.new.perform(subscription.id)
          rescue => e
            Rails.logger.error "Error fetching YouTube videos in dashboard: #{e.message}"
            # Fallback to background job
            FetchYoutubeVideosJob.perform_async(subscription.id)
          end
        end
        
        # Get YouTube videos from database (top 5 by view count)
        youtube_videos = subscription.youtube_videos
                                    .order(view_count: :desc)
                                    .limit(5)
        
        platform_videos[platform] = youtube_videos.map do |video|
          {
            video_id: video.video_id,
            title: video.title,
            description: video.description,
            view_count: video.view_count,
            like_count: video.like_count,
            comment_count: video.comment_count,
            created_at_tiktok: video.published_at,
            thumbnail_url: video.thumbnail_url,
            platform: 'youtube',
            source: 'database'
          }
        end
      else
        platform_videos[platform] = []
      end
    end
    
    platform_videos
  end

  def load_platform_analytics(subscription)
    platform = subscription.platform
    
    case platform
    when 'youtube'
      begin
        youtube_service = YoutubeService.new(subscription)
        
        if youtube_service.analytics_api_available?
          analytics_data = youtube_service.get_analytics_data(30.days.ago, Date.current)
          realtime_data = youtube_service.get_realtime_analytics
          
          {
            demographics: analytics_data[:demographics] || {},
            top_videos: analytics_data[:top_videos] || [],
            realtime: realtime_data || {},
            has_analytics_api: true
          }
        else
          { has_analytics_api: false }
        end
      rescue => e
        Rails.logger.error "Failed to fetch YouTube Analytics data: #{e.message}"
        { has_analytics_api: false, error: e.message }
      end
    when 'tiktok'
      begin
        tiktok_service = TiktokService.new(subscription)
        
        # Get comprehensive TikTok analytics
        public_stats = tiktok_service.get_public_stats
        analytics_48h = tiktok_service.generate_48_hour_analytics
        live_stats = tiktok_service.get_live_stats
        videos = tiktok_service.fetch_videos_with_analytics
        
        {
          overview: public_stats,
          analytics_48h: analytics_48h,
          live_stats: live_stats,
          recent_videos: videos.first(10),
          engagement_metrics: {
            average_engagement_rate: analytics_48h[:average_engagement_rate],
            peak_hour: analytics_48h[:peak_hour],
            total_engagement_48h: analytics_48h[:total_engagement_48h]
          },
          has_analytics_api: true,
          platform: 'tiktok'
        }
      rescue => e
        Rails.logger.error "Failed to fetch TikTok Analytics data: #{e.message}"
        { has_analytics_api: false, error: e.message, platform: 'tiktok' }
      end
    else
      { has_analytics_api: false, platform_not_supported: true }
    end
  end
  
  def calculate_yearly_history(platform = nil)
    yearly_history = {}
    
    end_date = Date.current
    start_date = 365.days.ago.to_date
    yearly_labels = (start_date..end_date).map { |date| date.strftime('%Y-%m-%d') }
    
    subscriptions = current_user.subscriptions.active
    subscriptions = subscriptions.where(platform: platform) if platform.present?
    
    subscriptions.find_each do |subscription|
      platform_key = subscription.platform
      
      # Single efficient query for the year
      yearly_stats = subscription.daily_stats
                                .where(date: start_date..end_date)
                                .order(:date)
                                .pluck(:date, :views, :followers, :revenue)
      
      # Create date index mapping for O(1) lookups
      date_indices = {}
      yearly_labels.each_with_index { |date, i| date_indices[date] = i }
      
      # Initialize arrays with nulls
      full_views = Array.new(yearly_labels.length, nil)
      full_followers = Array.new(yearly_labels.length, nil)
      full_revenue = Array.new(yearly_labels.length, nil)
      
      # Fill in data efficiently
      yearly_stats.each do |date, views, followers, revenue|
        date_str = date.strftime('%Y-%m-%d')
        if (index = date_indices[date_str])
          full_views[index] = views || 0
          full_followers[index] = followers || 0
          full_revenue[index] = revenue || 0
        end
      end
      
      yearly_history[platform_key] = {
        labels: yearly_labels,
        views: full_views,
        followers: full_followers,
        revenue: full_revenue
      }
    end
    
    yearly_history
  end

  def acknowledge_subscription_status
    if current_user
      current_user.acknowledge_subscription_status!
      render json: { success: true }
    else
      render json: { success: false, error: 'Not authenticated' }, status: :unauthorized
    end
  end

  def calculate_top_videos
    # Collect all videos from all platforms for the time frame
    all_videos = []
    
    # Get videos from platform_videos (database videos and API videos)
    platform_videos = calculate_platform_videos
    
    platform_videos.each do |platform, videos|
      next unless videos&.any?
      
      videos.each do |video|
        # Handle both database videos and API video objects
        video_data = {
          platform: platform,
          title: (video.respond_to?(:title) ? video.title : video[:title]) || 'Untitled Video',
          video_id: video.respond_to?(:video_id) ? video.video_id : video[:video_id],
          views: (video.respond_to?(:view_count) ? video.view_count : video[:view_count]) || 0,
          likes: (video.respond_to?(:like_count) ? video.like_count : video[:like_count]) || 0,
          comments: (video.respond_to?(:comment_count) ? video.comment_count : video[:comment_count]) || 0,
          thumbnail_url: (video.respond_to?(:thumbnail_url) ? video.thumbnail_url : video[:thumbnail_url]) || nil,
          source: 'platform_data'
        }
        
        # Generate appropriate link
        if video.respond_to?(:id) && video.id.present?
          video_data[:link] = Rails.application.routes.url_helpers.video_path(video)
          video_data[:link_target] = '_self'
        elsif video_data[:video_id].present?
          case platform.downcase
          when 'youtube'
            video_data[:link] = "https://www.youtube.com/watch?v=#{video_data[:video_id]}"
          when 'tiktok'
            video_data[:link] = "https://www.tiktok.com/@username/video/#{video_data[:video_id]}"
          else
            video_data[:link] = "#"
          end
          video_data[:link_target] = '_blank'
        else
          video_data[:link] = "#"
          video_data[:link_target] = '_self'
        end
        
        all_videos << video_data
      end
    end
    
    # Sort by views and get top 5
    all_videos.sort_by { |v| -(v[:views] || 0) }.first(5)
  end

  def calculate_summary_title
    case @selected_time_window.to_s
    when '7'
      "Last 7 Days Summary"
    when '28'
      "Last 28 Days Summary"
    when '90'
      "Last 90 Days Summary"
    when '365'
      "Last 365 Days Summary"
    when '2025'
      "2025 Summary"
    when '2024'
      "2024 Summary"
    when 'custom'
      if @start_date && @end_date
        if @start_date == @end_date
          "#{@start_date.strftime('%B %d, %Y')} Summary"
        elsif @start_date.year == @end_date.year
          if @start_date.month == @end_date.month
            "#{@start_date.strftime('%B %d')} - #{@end_date.strftime('%d, %Y')} Summary"
          else
            "#{@start_date.strftime('%b %d')} - #{@end_date.strftime('%b %d, %Y')} Summary"
          end
        else
          "#{@start_date.strftime('%b %d, %Y')} - #{@end_date.strftime('%b %d, %Y')} Summary"
        end
      else
        "Custom Range Summary"
      end
    else
      "Last #{@selected_time_window} Days Summary"
    end
  end

  # Public helper to detect demo mode
  private
  def demo_mode?
    # If user explicitly disabled demo mode, respect that choice
    # Handle case where demo_mode column doesn't exist yet
    if current_user&.respond_to?(:demo_mode) && current_user&.has_attribute?(:demo_mode)
      return false if current_user.demo_mode == false
    end
    
    # Otherwise, use user preference or global setting
    if current_user
      current_user.demo_mode?
    else
      begin
        DemoMode.enabled?
      rescue NameError
        # Fallback if DemoMode module isn't loaded
        ENV['CREATORHUB_DEMO_MODE'] == 'true'
      end
    end
  end

  # Generate 28 days of demo view data
  def demo_views_last_28_days
    start_date = 27.days.ago.to_date
    (0..27).map do |i|
      {
        date: (start_date + i).to_s,
        views: rand(800..2500)
      }
    end
  end

  # Determine the selected date range for dashboard
  def set_date_range
    # Preferred param is `period` coming from the Turbo-enabled dropdown.
    input_key = (params[:period] || params[:range]).presence || 'last_28'

    case input_key.to_s
    when 'last_7'
      key = :last_7
      range = 7.days.ago.to_date..1.day.ago.to_date
    when 'last_90'
      key = :last_90
      range = 90.days.ago.to_date..1.day.ago.to_date
    when 'last_365'
      key = :last_365
      range = 365.days.ago.to_date..1.day.ago.to_date
    when 'custom'
      # Custom ranges rely on explicit dates passed in; fall back safely.
      start_param = params[:start_date] || params[:start]
      end_param   = params[:end_date]   || params[:end]

      begin
        start_date = Date.parse(start_param) if start_param.present?
        end_date   = Date.parse(end_param)   if end_param.present?
      rescue ArgumentError
        # If parsing fails, ignore and fall through to default 28-day range.
      end

      if start_date && end_date
        key   = :custom
        range = start_date..end_date
      else
        key   = :last_28
        range = 28.days.ago.to_date..1.day.ago.to_date
      end
    else
      # Default and legacy mappings
      key   = :last_28 if input_key.to_s == 'last_28'
      key ||= input_key.to_sym rescue :last_28
      range = DATE_RANGES.fetch(key, DATE_RANGES[:last_28])
    end

    @range_key    = key
    @range_start  = range.first
    @range_end    = range.last
  end

  # Generate demo chart points for any date range
  def demo_views_between(start_date, end_date)
    (start_date..end_date).map { |date| { date: date.to_s, views: rand(800..2500) } }
  end
end
