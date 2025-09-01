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

  # Demo data injection removed - always use real data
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
      # Check for deactivated subscriptions that need re-authentication
      # SAFETY: Only reactivate if there's no active YouTube subscription already
      active_youtube_count = current_user.subscriptions.where(platform: 'youtube', active: true).count
      deactivated_youtube_subs = current_user.subscriptions.where(platform: 'youtube', active: false)
      
      if deactivated_youtube_subs.any? && active_youtube_count == 0
        Rails.logger.info "[Dashboard] 🧹 Found #{deactivated_youtube_subs.count} deactivated YouTube subscriptions - cleaning up stale records"
        
        # Instead of reactivating old subscriptions (which have invalid tokens),
        # just clean them up and let user connect fresh
        stale_count = deactivated_youtube_subs.count
        deactivated_youtube_subs.destroy_all
        
        Rails.logger.info "[Dashboard] ✅ Cleaned up #{stale_count} stale YouTube subscriptions - user can now connect fresh"
      elsif deactivated_youtube_subs.any? && active_youtube_count > 0
        Rails.logger.info "[Dashboard] ⚠️ Skipping reactivation: #{deactivated_youtube_subs.count} deactivated subs found, but #{active_youtube_count} active subs already exist"
        # Clean up old deactivated subscriptions to prevent confusion
        deactivated_youtube_subs.destroy_all
        Rails.logger.info "[Dashboard] 🧹 Cleaned up #{deactivated_youtube_subs.count} old deactivated subscriptions"
      end

      # Force re-auth for YouTube if missing analytics scope or expired tokens
      yt_sub = current_user.subscriptions.active.find_by(platform: 'youtube')
      if yt_sub&.missing_youtube_analytics_scope?
        Rails.logger.warn "[Dashboard] 🔐 Forcing YouTube re-auth for user #{current_user.id} - missing scope: #{yt_sub.scope}"
        redirect_to auth_youtube_path(analytics: 'true'), allow_other_host: true
        return
      elsif yt_sub&.token_expired?
        Rails.logger.warn "[Dashboard] 🔐 Forcing YouTube re-auth for user #{current_user.id} - token expired"
        redirect_to auth_youtube_path(analytics: 'true'), allow_other_host: true
        return
      elsif yt_sub
        Rails.logger.info "[Dashboard] ✅ YouTube authentication validated for user #{current_user.id}"
      end

      # Redirect to proper URL with default parameters if none provided
      if params[:period].blank? && params[:platform].blank?
        platform_param = determine_default_platform
        redirect_to dashboard_path(period: 'last_28', platform: platform_param)
        return
      end

      load_dashboard_data
    else
      # Initialize empty variables for signed-out users
      @all_user_channels = []
      redirect_to new_user_session_path, alert: 'Please sign in to access your dashboard.'
    end
  end

  # AJAX endpoint for loading heavy analytics data
  def load_analytics_data
    return head :unauthorized unless user_signed_in?
    
    @subscriptions = current_user.subscriptions.active
    platform = params[:platform]
    
    if platform.present?
      # Apply eager loading when we need to access associated data
      @subscriptions = @subscriptions.includes(:youtube_videos, :tik_tok_videos, :daily_view_trackings)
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
    
    @subscriptions = current_user.subscriptions.active.includes(:youtube_videos, :tik_tok_videos, :daily_view_trackings)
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
    # *** CACHE-FIRST LOADING: Check for cached dashboard data first ***
    cache_key = "dashboard_instant_#{current_user.id}_#{params[:platform]}_#{params[:channel]}_#{params[:time_window]}"
    cached_dashboard_data = Rails.cache.read(cache_key)
    
    if cached_dashboard_data && !params[:force_refresh]
      Rails.logger.info "[Dashboard] 🚀 INSTANT LOAD: Using cached dashboard data (#{cache_key})"
      
      # Restore cached instance variables for instant display
      cached_dashboard_data.each do |key, value|
        instance_variable_set("@#{key}", value)
      end
      
      # Set flag to indicate this is cached data
      @using_cached_data = true
      @cache_timestamp = cached_dashboard_data[:cache_timestamp]
      
      # Trigger background refresh if cache is older than 5 minutes
      if @cache_timestamp && @cache_timestamp < 5.minutes.ago
        Rails.logger.info "[Dashboard] 🔄 Cache is #{((Time.current - @cache_timestamp) / 60).round(1)} minutes old - triggering background refresh"
        trigger_background_dashboard_refresh
      end
      
      return # Exit early with cached data
    end
    
    Rails.logger.info "[Dashboard] 📊 FRESH LOAD: Loading dashboard data from database"
    @using_cached_data = false
    
    # Load subscriptions without eager loading first (for channel filtering)
    @subscriptions = current_user.subscriptions.active.order(:account_name)
    
    # Always initialize all_user_channels regardless of demo mode
    @all_user_channels = current_user.subscriptions.active
                         .order(:account_name)
    
    # Always use real data - no demo mode override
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
    
    # 🔍 DEBUG CHANNEL PARAM
    Rails.logger.warn "🔍 CHANNEL DEBUG: params[:channel] = '#{params[:channel]}', channel_param = '#{channel_param}'"
    
    if channel_param == 'all'
      # Use cached subscription IDs to avoid additional query
      @channel_ids = @subscriptions.pluck(:id)
      @selected_channel = 'all'
    elsif channel_param == 'total' || channel_param.blank?
      # Total mode: combine all channels but show as single aggregated line
      # Use cached subscription IDs to avoid additional query
      @channel_ids = @subscriptions.pluck(:id)
      @selected_channel = 'total'
    else
      @channel_ids = [channel_param.to_i]
      @selected_channel = channel_param.to_i
      
      # Find the selected subscription for display
      @selected_subscription = current_user.subscriptions.find_by(id: @selected_channel)
    end
    
    Rails.logger.warn "🎯 Dashboard filtering - Channel param: #{channel_param}, Selected channel: #{@selected_channel}, Channel IDs: #{@channel_ids}"
    
    # Filter subscriptions by the selected channel(s) and then apply eager loading
    @subscriptions = @subscriptions.where(id: @channel_ids)
                     .includes(:youtube_videos, :tik_tok_videos, :daily_view_trackings)
    
    # *** MULTI-CHANNEL SUPPORT ***
    # Multiple active YouTube subscriptions are now supported and expected
    youtube_subs = @subscriptions.where(platform: 'youtube', active: true)
    if youtube_subs.count > 1
      Rails.logger.info "[MULTI-CHANNEL] ✅ User #{current_user.id} has #{youtube_subs.count} active YouTube channels: #{youtube_subs.pluck(:account_name).join(', ')}"
    end
    
    # *** INITIAL SYNC DETECTION ***
    # Check if any subscription needs initial sync (fresh connections)
    @subscriptions_needing_initial_sync = @subscriptions.select(&:needs_initial_sync?)
    @dashboard_should_force_loading = @subscriptions_needing_initial_sync.any?
    
    if @dashboard_should_force_loading
      Rails.logger.info "[InitialSync] 🔄 Dashboard forcing loading state - #{@subscriptions_needing_initial_sync.count} subscriptions need initial sync"
      @subscriptions_needing_initial_sync.each do |sub|
        Rails.logger.info "[InitialSync]   - Subscription #{sub.id} (#{sub.display_name}) needs initial sync"
      end
    else
      Rails.logger.debug "[InitialSync] ✅ All subscriptions have completed initial sync"
    end
    
    if @subscriptions.any? || @has_permanent_access
      # Fetch the latest YouTube summary if available
      @youtube_summary = current_user.youtube_summaries.order(fetched_at: :desc).first

      # Optimized cache strategy with longer times to reduce server load
      
      # Quick cache check for basic stats (10 minute cache - increased from 1 minute)
      # Include selected channel in cache key to prevent cross-channel cache conflicts
      cache_key = "dashboard_quick_stats_v3_#{current_user.id}_#{@selected_platform}_#{@selected_time_window}_#{@selected_channel}"
      @stats = Rails.cache.fetch(cache_key, expires_in: 10.minutes, race_condition_ttl: 30.seconds) do
        calculate_quick_stats
      end
      
      # Quick platform stats (5 minute cache - increased from 30 seconds)
      platform_cache_key = "dashboard_platform_stats_v2_#{current_user.id}_#{@selected_platform}"
      @platform_stats = Rails.cache.fetch(platform_cache_key, expires_in: 5.minutes, race_condition_ttl: 30.seconds) do
        calculate_platform_stats
      end
      
      # Chart data (20 minute cache since it's expensive - increased from 5 minutes)
      # Include selected channel in cache key to prevent cross-channel cache conflicts
      chart_cache_key = "dashboard_chart_data_v3_#{current_user.id}_#{@selected_platform}_#{@selected_time_window}_#{@selected_channel}_#{@start_date}_#{@end_date}"
      cached_chart_data = Rails.cache.fetch(chart_cache_key, expires_in: 20.minutes, race_condition_ttl: 60.seconds) do
        calculate_chart_data
      end
      
      @chart_data = cached_chart_data[:chart_data]
      @chart_labels = cached_chart_data[:chart_labels]
      @platform_data = cached_chart_data[:platform_data]
      
      # Set chart_points for JavaScript components (convert chart data to simple format)
      Rails.logger.info "📊 CHART DATA DEBUG:" if Rails.env.development?
      Rails.logger.info "📊   @chart_data present: #{@chart_data.present?}" if Rails.env.development?
      Rails.logger.info "📊   @chart_data keys: #{@chart_data&.keys}" if Rails.env.development?
      Rails.logger.info "📊   @chart_data['youtube'] present: #{@chart_data&.[]('youtube').present?}" if Rails.env.development?
      Rails.logger.info "📊   @chart_labels present: #{@chart_labels.present?}" if Rails.env.development?
      Rails.logger.info "📊   @chart_labels length: #{@chart_labels&.length}" if Rails.env.development?
      Rails.logger.info "📊   User subscriptions: #{current_user.subscriptions.active.count}" if Rails.env.development?
      
      # Use the SAME data source as KPIs to ensure consistency
      @chart_points = begin
        # Use the filtered subscriptions from channel filtering logic
        youtube_subscriptions = @subscriptions.where(platform: 'youtube')
        
        if youtube_subscriptions.any?
          Rails.logger.info "📊 Building chart data for #{youtube_subscriptions.count} filtered YouTube channels (selected: #{@selected_channel})" if Rails.env.development?
          
          # Handle different channel modes
          if @selected_channel == 'total'
            # Total mode: combine all channels into single aggregated data
            Rails.logger.info "📊 Total mode: aggregating #{youtube_subscriptions.count} channels" if Rails.env.development?
            chart_data_with_estimates = YoutubeDailyMetricsService.get_period_with_estimates(current_user, 28, 'total')
          elsif @selected_channel == 'all'
            # Multi-channel mode: show separate lines for each channel  
            Rails.logger.info "📊 Multi-channel mode: #{youtube_subscriptions.count} channels" if Rails.env.development?
            
            # Multi-channel mode: show separate lines for each channel
            chart_data_with_estimates = YoutubeDailyMetricsService.get_period_with_estimates(current_user, 28, 'all')
          else
            # Individual channel mode: show specific channel
            Rails.logger.info "📊 Individual channel mode: selected channel #{@selected_channel}" if Rails.env.development?
            chart_data_with_estimates = YoutubeDailyMetricsService.get_period_with_estimates(current_user, 28, @selected_channel)
          end
          
          Rails.logger.info "📊   Chart data from service: #{chart_data_with_estimates.is_a?(Hash) ? 'multi-channel hash' : "#{chart_data_with_estimates.length} points"}" if Rails.env.development?
          Rails.logger.info "📊   Sample data: #{chart_data_with_estimates.is_a?(Hash) ? chart_data_with_estimates.keys : chart_data_with_estimates.first(3).inspect}" if Rails.env.development?
          Rails.logger.info "📊   Chart data debug - Raw data: #{chart_data_with_estimates.inspect}" if Rails.env.development? && chart_data_with_estimates.is_a?(Array) && chart_data_with_estimates.length < 5
          
          # Convert to the format expected by the frontend
          if chart_data_with_estimates.is_a?(Hash) && chart_data_with_estimates[:type] == 'multi_channel'
            # Multi-channel data: pass the complete structure to frontend
            Rails.logger.info "📊 Passing multi-channel data structure to frontend" if Rails.env.development?
            chart_data_with_estimates
          elsif chart_data_with_estimates.is_a?(Array)
            # Single channel data: convert to points array
          points = chart_data_with_estimates.map do |point|
            {
              "date" => point[:date].strftime("%Y-%m-%d"),
                "views" => (point[:views] || 0).to_i,
              "estimated" => point[:estimated] || false
            }
          end
          
          total_views = points.sum { |p| p['views'] }
          Rails.logger.info "📊 ✅ Using REAL YouTube data: #{points.length} data points, total views: #{total_views}" if Rails.env.development?
          Rails.logger.warn "📊 🚨 CHART DATA FOR BROWSER: #{points.length} points, #{total_views} total views" if Rails.env.development?
          Rails.logger.debug "📊 Chart points sample: #{points.first(3).inspect}" if Rails.env.development?
          
          points
          else
            # Fallback for unexpected data structure
            Rails.logger.warn "📊 ⚠️  Unexpected chart data structure: #{chart_data_with_estimates.class}" if Rails.env.development?
            []
          end
        else
          Rails.logger.info "📊 ⚠️  No YouTube subscriptions found" if Rails.env.development?
          []
        end
      rescue => e
        Rails.logger.error "📊 ❌ Error creating chart points: #{e.message}"
        Rails.logger.error "📊 ❌ #{e.backtrace.first(3).join('\n')}"
        []
      end
      
      # 🔧 CRITICAL FIX: Separate multi-channel data from single-channel data
      # The dashboard view expects @multi_channel_data as a separate variable
      if @chart_points.is_a?(Hash) && @chart_points[:type] == 'multi_channel'
        Rails.logger.info "🔧 FIXED: Extracting multi-channel data for frontend" if Rails.env.development?
        @multi_channel_data = @chart_points
        @chart_points = []  # Empty for multi-channel mode - component uses @multi_channel_data instead
      else
        @multi_channel_data = nil  # Single channel mode
      end
      
      # Don't use demo data fallback to prevent flickering
      # Let the frontend handle empty state gracefully
      if @chart_points.empty?
        Rails.logger.info "📊 ⚠️  No chart data available - frontend will show empty state" if Rails.env.development?
        Rails.logger.info "📊 ⚠️  Debug: Active subscriptions = #{current_user.subscriptions.active.count}" if Rails.env.development?
        Rails.logger.info "📊 ⚠️  Debug: YouTube subscriptions = #{current_user.subscriptions.active.where(platform: 'youtube').count}" if Rails.env.development?
        @chart_points = []
      else
        # Handle different chart data formats safely
        if @chart_points.is_a?(Hash) && @chart_points[:type] == 'multi_channel'
          Rails.logger.info "📊 ✅ Multi-channel chart data ready: #{@chart_points[:channels]&.keys&.count || 0} channels" if Rails.env.development?
        elsif @chart_points.is_a?(Array)
          total_views = @chart_points.sum { |p| p.is_a?(Hash) ? (p['views'] || 0) : 0 }
          Rails.logger.info "📊 ✅ Chart data ready: #{@chart_points.length} points, total views: #{total_views}" if Rails.env.development?
        else
          Rails.logger.info "📊 ✅ Chart data ready: #{@chart_points.inspect}" if Rails.env.development?
        end
      end
      
      # Videos (10 minute cache - increased from 2 minutes)
      videos_cache_key = "dashboard_videos_v2_#{current_user.id}_#{@selected_platform}"
      @platform_videos = Rails.cache.fetch(videos_cache_key, expires_in: 10.minutes, race_condition_ttl: 30.seconds) do
        calculate_platform_videos
      end
      
      @videos = @platform_videos['tiktok'] || []
      
      # Initialize analytics data as empty - will be loaded via AJAX if needed
      @analytics_data = {}
      
      # Skip heavy yearly history calculation - will be loaded via AJAX
      @yearly_history = {}
      
      # Check loading state BEFORE enqueueing jobs to capture the true initial state
      any_subscription_needs_jobs = @subscriptions.any? do |sub|
        if sub.platform == 'youtube'
          sub.needs_initial_jobs? || (sub.initial_jobs_enqueued? && YoutubeDailyMetric.where(
            subscription_id: sub.id,
            analytics_date: (Date.current - 7.days)..Date.current
          ).count == 0)
        else
          false
        end
      end
      
      # Set dashboard loading state based on job requirements
      @dashboard_should_force_loading = any_subscription_needs_jobs
      Rails.logger.info "[Dashboard] Force loading state: #{@dashboard_should_force_loading} (#{any_subscription_needs_jobs ? 'jobs needed' : 'no jobs needed'})"
      
      # *** SMART JOB MANAGEMENT: Replace old fixed-delay system ***
      subscriptions_needing_jobs = @subscriptions.select do |subscription|
        if subscription.platform == 'youtube'
          if subscription.needs_initial_jobs?
            true
          elsif subscription.initial_jobs_enqueued?
            # Check if jobs were enqueued but produced no actual data
            recent_data_count = YoutubeDailyMetric.where(
              subscription_id: subscription.id,
              analytics_date: (Date.current - 7.days)..Date.current
            ).count
            
            if recent_data_count == 0
              # Reset the flag so jobs can be re-enqueued
              subscription.update!(initial_jobs_enqueued: false)
              true
            else
              false
            end
          else
            false
          end
        else
          false
        end
      end
      
      if subscriptions_needing_jobs.any?
        subscription_ids = subscriptions_needing_jobs.map(&:id)
        Rails.logger.info "[Dashboard] 🚀 Using SmartJobManager for #{subscription_ids.size} subscriptions: #{subscription_ids}"
        
        begin
          # Use smart job manager for intelligent scheduling
          SmartYoutubeJobManager.schedule_initial_sync(
            current_user.id,
            subscription_ids,
            {
              'source' => 'dashboard_load',
              'has_cached_data' => !@dashboard_should_force_loading
            }
          )
          
          # Mark jobs as enqueued to prevent duplicates
          subscriptions_needing_jobs.each(&:mark_initial_jobs_enqueued!)
          
          Rails.logger.info "[Dashboard] ✅ SmartJobManager successfully scheduled jobs for #{subscription_ids.size} subscriptions"
        rescue => e
          Rails.logger.error "[Dashboard] ❌ SmartJobManager failed: #{e.message}"
          Rails.logger.error "[Dashboard] ❌ Backtrace: #{e.backtrace.first(5).join('\n')}"
          
          # Fallback to old system if smart manager fails
          Rails.logger.warn "[Dashboard] 🔄 Falling back to legacy job scheduling"
          subscriptions_needing_jobs.each do |subscription|
            FetchYoutubeAnalyticsJob.perform_async(subscription.id)
            subscription.mark_initial_jobs_enqueued!
          end
        end
      else
        Rails.logger.info "[Dashboard] ✅ No subscriptions need job enqueueing"
      end

      # Build KPI summary with NEW loading state detection
      begin
        # Use the SAME data source as the chart for consistency
        if @selected_platform.blank? || @selected_platform == 'youtube'
          subscription_ids = @subscriptions.pluck(:id)
          
          Rails.logger.info "[Dashboard] 📊 Calculating KPIs for subscriptions: #{subscription_ids}"
          Rails.logger.info "[Dashboard] 📊 Date range: #{@range_start} to #{@range_end}"
          
          # Calculate filtered cross-platform stats for Platform Insights
          begin
            @filtered_platform_stats = calculate_filtered_platform_stats
            Rails.logger.info "[Dashboard] 🎯 Filtered platform stats calculated: #{@filtered_platform_stats}"
          rescue => e
            Rails.logger.error "[Dashboard] 🎯 Error calculating filtered platform stats: #{e.message}"
            Rails.logger.error "[Dashboard] 🎯 Backtrace: #{e.backtrace.first(5).join('\n')}"
            @filtered_platform_stats = {}
          end
          
          if subscription_ids.any?
            # Use the SAME logic as chart calculation for consistency
            total_views = 0
            total_watch_hours = 0
            total_subs = 0
            total_revenue = 0
            
            @subscriptions.each do |subscription|
              if subscription.platform == 'youtube'
                # For YouTube, calculate views from actual chart data points ONLY
                Rails.logger.info "[Dashboard] 📊 Calculating views from chart data for subscription #{subscription.id}"
                
                # Get the same chart data that will be displayed to the user
                chart_data_with_estimates = YoutubeDailyMetricsService.get_last_28_days_with_estimates_for_subscription(subscription)
                
                # ONLY sum views from chart data points that have valid data, in correct order
                period_views = calculate_total_views_from_chart_data(chart_data_with_estimates)
                
                # Get other metrics from database for watch time, revenue, etc.
                youtube_metrics = YoutubeDailyMetric.where(
                  subscription_id: subscription.id,
                  analytics_date: @range_start..@range_end
                )
                
                if youtube_metrics.any?
                  period_watch_minutes = youtube_metrics.sum(:watch_time_minutes) || 0
                  period_watch_hours = (period_watch_minutes / 60.0).round(1)
                  period_revenue = youtube_metrics.sum(:revenue) || 0
                  
                  # Calculate subscriber change (difference between first and last)
                  first_metric = youtube_metrics.order(:analytics_date).first
                  last_metric = youtube_metrics.order(:analytics_date).last
                  period_subs = 0
                  if first_metric&.subscribers && last_metric&.subscribers
                    period_subs = last_metric.subscribers - first_metric.subscribers
                  end
                else
                  period_watch_hours = 0
                  period_revenue = 0
                  period_subs = 0
                end
                
                total_views += period_views
                total_watch_hours += period_watch_hours
                total_subs += period_subs
                total_revenue += period_revenue
                
                Rails.logger.info "[Dashboard] 📊   YouTube subscription #{subscription.id}: #{period_views} views (from chart), #{period_watch_hours}h watch time, #{period_subs} subs change, $#{period_revenue.round(2)} revenue"
              else
                # For non-YouTube platforms, use existing logic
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
                  
                  # Estimate watch time from views (4 minutes per view)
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
            end
            
            # NEW loading state calculation per architecture
            has_data = total_views > 0 || total_subs.abs > 0 || total_revenue > 0
            jobs_running = current_user.youtube_jobs_running?
            # Use pre-calculated value from before job enqueueing for accurate initial state
            
            # Special case: if we just connected (indicated by flash notice), force loading state
            just_connected = flash[:notice]&.include?("Connected YouTube") || false
            
            # Loading state now handled by React components with ActionCable
            
            Rails.logger.info "[Dashboard] 📊 Loading State Analysis:"
            Rails.logger.info "[Dashboard]   has_data=#{has_data}"
            Rails.logger.info "[Dashboard]   jobs_running=#{jobs_running}"
            Rails.logger.info "[Dashboard]   any_subscription_needs_jobs=#{any_subscription_needs_jobs}"
            Rails.logger.info "[Dashboard]   just_connected=#{just_connected}"
            # React components will handle loading states via ActionCable
            Rails.logger.info "[Dashboard] 📊 Final KPI Results:"
            Rails.logger.info "[Dashboard]   total_views=#{total_views}"
            Rails.logger.info "[Dashboard]   total_watch_hours=#{total_watch_hours.round(2)}"
            Rails.logger.info "[Dashboard]   total_subs=#{total_subs}"
            Rails.logger.info "[Dashboard]   total_revenue=#{total_revenue.round(2)}"
            Rails.logger.info "[Dashboard]   has_data=#{has_data}"
            Rails.logger.info "[Dashboard]   jobs_running=#{jobs_running}"
            # Real-time loading now handled by React components
            
            # Calculate live subscriber metrics
            live_subscriber_data = calculate_live_subscriber_metrics(@subscriptions)
            Rails.logger.info "[Dashboard] 📊 Live subscriber data: #{live_subscriber_data}"
            
            # Get filtered top videos for the selected channels
            @filtered_top_videos = get_filtered_top_videos
            
            @kpi = {
              views:       total_views.to_i,
              watch_hours: total_watch_hours.round(1),
              subs:        total_subs.to_i,
              revenue:     total_revenue.round(2),
              live_subscribers: live_subscriber_data[:total_subscribers],
              daily_subscriber_gain: live_subscriber_data[:daily_gain],
              daily_subscriber_loss: live_subscriber_data[:daily_loss],
              hourly_velocity: live_subscriber_data[:hourly_velocity],
              last_update: live_subscriber_data[:last_update]
            }
          else
            # No YouTube subscriptions
            @kpi = { 
              views: 0, 
              watch_hours: 0, 
              subs: 0, 
              revenue: 0,
              live_subscribers: 0,
              daily_subscriber_gain: 0,
              daily_subscriber_loss: 0,
              hourly_velocity: 0.0,
              last_update: nil
            }
            Rails.logger.info "[Dashboard] 📊 No YouTube subscriptions - showing empty state"
          end
        else
          # Non-YouTube platforms - use existing chart data logic
          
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
          
          Rails.logger.info "[Dashboard] 📊 Non-YouTube platform: #{@selected_platform}"
        end
        
      rescue => e
        Rails.logger.error "[Dashboard] ❌ Error calculating KPIs: #{e.class.name} - #{e.message}"
        Rails.logger.error "[Dashboard] ❌ Backtrace: #{e.backtrace.first(5).join('\n')}"
        
        # Fallback on error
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
    
    # *** CACHE DASHBOARD DATA: Save for instant loading next time ***
    unless @using_cached_data
      cache_dashboard_data_for_instant_loading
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
      # Handle different channel modes for quick stats
      if @selected_channel.is_a?(Integer)
        # Individual channel: use the specific subscription
      subscription = @subscriptions.first
      view_trackings = subscription&.daily_view_trackings
                                  &.where(tracked_date: start_date..end_date)
                                  &.order(:tracked_date)
      else
        # All channels or total: aggregate data from all filtered subscriptions
        view_trackings = DailyViewTracking.joins(:subscription)
                                          .where(subscriptions: { id: @subscriptions.pluck(:id) })
                                          .where(tracked_date: start_date..end_date)
                                          .order(:tracked_date)
      end
      
      if view_trackings&.any?
        if @selected_channel.is_a?(Integer)
          # Individual channel: use the latest entry for current totals
        latest_tracking = view_trackings.last
          views = latest_tracking.total_views || 0
          followers = latest_tracking.total_subscribers || 0
        else
          # Multiple channels: aggregate the latest data from each channel
          latest_by_subscription = view_trackings.group_by(&:subscription_id)
                                                .transform_values(&:last)
          views = latest_by_subscription.values.sum { |tracking| tracking.total_views || 0 }
          followers = latest_by_subscription.values.sum { |tracking| tracking.total_subscribers || 0 }
        end
        
        {
          views: views,
          followers: followers,
          revenue: @selected_channel.is_a?(Integer) ? (latest_tracking.estimated_revenue&.to_f || 0) : latest_by_subscription.values.sum { |tracking| tracking.estimated_revenue&.to_f || 0 },
          combined_followers: followers,
          recent_views_48hr: {},
          realtime_enabled: @selected_channel.is_a?(Integer) ? (subscription&.enable_realtime || false) : @subscriptions.any?(&:enable_realtime)
        }
      else
        # Fall back to daily stats for the time window
        if @selected_channel.is_a?(Integer)
          # Individual channel fallback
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
        else
          # Multiple channels fallback - aggregate from all subscriptions
          all_daily_stats = DailyStat.joins(:subscription)
                                     .where(subscriptions: { id: @subscriptions.pluck(:id) })
                                     .where(date: start_date..end_date)
                                     .order(:date)
          
          if all_daily_stats.any?
            latest_by_subscription = all_daily_stats.group_by(&:subscription_id)
                                                   .transform_values(&:last)
            {
              views: latest_by_subscription.values.sum { |stat| stat.views || 0 },
              followers: latest_by_subscription.values.sum { |stat| stat.followers || 0 },
              revenue: latest_by_subscription.values.sum { |stat| stat.revenue || 0 },
              combined_followers: latest_by_subscription.values.sum { |stat| stat.followers || 0 },
              recent_views_48hr: {},
              realtime_enabled: @subscriptions.any?(&:enable_realtime)
            }
          else
            { views: 0, followers: 0, revenue: 0, combined_followers: 0, recent_views_48hr: {}, realtime_enabled: false }
          end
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

  # Calculate platform stats filtered by current channel selection
  def calculate_filtered_platform_stats
    return {} unless @subscriptions&.any?
    
    platform_stats = {}
    
    Rails.logger.info "[Dashboard] 🎯 Calculating filtered platform stats for subscriptions: #{@subscriptions.pluck(:id)}"
    Rails.logger.info "[Dashboard] 🎯 Date range: #{@range_start} to #{@range_end}"
    
    @subscriptions.each do |subscription|
      platform = subscription.platform
      platform_stats[platform] ||= {
        views: 0,
        followers: 0,
        revenue: 0,
        realtime_enabled: false,
        watch_time_hours: 0,
        net_subscribers: 0
      }
      
      if platform == 'youtube'
        # Use the SAME per-channel estimation logic as KPI calculation
        metrics = YoutubeDailyMetric.where(
          subscription_id: subscription.id,
          analytics_date: @range_start..@range_end
        )
        
        # Get per-channel data with estimates (consistent with KPI calculation)
        chart_data_with_estimates = YoutubeDailyMetricsService.get_last_28_days_with_estimates_for_subscription(subscription)
        total_views = chart_data_with_estimates.sum { |point| point[:views] || 0 }
        total_watch_minutes = metrics.sum(:watch_time_minutes) || 0
        total_watch_hours = (total_watch_minutes / 60.0).round(1)
        
        # Get net subscribers change for the period
        first_metric = metrics.order(:analytics_date).first
        last_metric = metrics.order(:analytics_date).last
        net_subs_change = 0
        if first_metric && last_metric && first_metric.subscribers && last_metric.subscribers
          net_subs_change = last_metric.subscribers - first_metric.subscribers
        end
        
        platform_stats[platform][:views] += total_views
        platform_stats[platform][:watch_time_hours] += total_watch_hours
        platform_stats[platform][:net_subscribers] += net_subs_change
        
        Rails.logger.info "[Dashboard] 🎯 YouTube subscription #{subscription.id} (#{subscription.account_name}): #{total_views} views, #{total_watch_hours}h watch time"
        
      else
        # Use DailyStat for other platforms
        stats = subscription.daily_stats.where(date: @range_start..@range_end)
        
        total_views = stats.sum(:views) || 0
        total_followers = stats.sum(:followers) || 0
        total_revenue = stats.sum(:revenue) || 0
        
        platform_stats[platform][:views] += total_views
        platform_stats[platform][:followers] += total_followers
        platform_stats[platform][:revenue] += total_revenue
        
        Rails.logger.info "[Dashboard] 🎯 #{platform.capitalize} subscription #{subscription.id}: #{total_views} views, #{total_followers} followers"
      end
      
      # Check if realtime is enabled for this subscription
      if subscription.enable_realtime
        platform_stats[platform][:realtime_enabled] = true
      end
    end
    
    Rails.logger.info "[Dashboard] 🎯 Final filtered platform stats: #{platform_stats}"
    platform_stats
  end
  
  def calculate_chart_data
    # Always use real data - no demo mode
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
  
  # Get top videos filtered by channel selection with 28-day view gains
  def get_filtered_top_videos
    return [] unless @subscriptions&.any?
    
    Rails.logger.info "[Dashboard] 🎬 Getting filtered top videos for channels: #{@channel_ids}"
    
    all_videos = []
    
    @subscriptions.each do |subscription|
      next unless subscription.platform == 'youtube'
      
      # Get videos from this subscription
      videos = subscription.youtube_videos.limit(20) # Get more to ensure we have enough after filtering
      
      videos.each do |video|
        # Calculate 28-day view gains for this video
        view_gains = calculate_video_view_gains(video, subscription)
        
        all_videos << {
          subscription_id: subscription.id,
          video_id: video.video_id,
          title: video.title,
          thumbnail_url: video.thumbnail_url,
          creator_name: subscription.account_name,
          platform: 'youtube',
          total_views: video.view_count || 0,
          view_gains_28d: view_gains,
          link: "https://www.youtube.com/watch?v=#{video.video_id}"
        }
      end
    end
    
    # Sort by 28-day view gains and get top 5
    top_videos = all_videos.sort_by { |v| -(v[:view_gains_28d] || 0) }.first(5)
    
    Rails.logger.info "[Dashboard] 🎬 Top videos: #{top_videos.map { |v| "#{v[:title][0..30]}... (+#{v[:view_gains_28d]})" }.join(', ')}"
    
    top_videos
  end
  
  # Calculate 28-day view gains for a specific video
  def calculate_video_view_gains(video, subscription)
    return 0 unless video.video_id.present?
    
    # This is a simplified calculation - in a real implementation you'd want to:
    # 1. Store daily view counts per video in YoutubeDailyMetric or similar
    # 2. Calculate the difference between 28 days ago and now
    # 
    # For now, we'll estimate based on total views and some heuristics
    # This should be replaced with actual daily tracking
    
    current_views = video.view_count || 0
    
    # Simple estimation: assume 10-30% of current views happened in last 28 days
    # This is just a placeholder - ideally you'd have daily view tracking per video
    estimated_gain = (current_views * 0.2).to_i
    
    # Ensure minimum gain for active videos
    estimated_gain = [estimated_gain, 1].max if current_views > 0
    
    estimated_gain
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

  # Calculate total views from chart data points ONLY - ensures KPI matches chart display
  def calculate_total_views_from_chart_data(chart_data_array)
    return 0 unless chart_data_array.is_a?(Array) && chart_data_array.any?
    
    Rails.logger.info "[Dashboard] 📊 🎯 Calculating total views from #{chart_data_array.length} chart data points"
    
    # Filter and sum views in correct order
    # 1. Filter out nil/invalid data points
    # 2. Extract views values  
    # 3. Sum in chronological order
    
    valid_data_points = chart_data_array.select do |point|
      point.is_a?(Hash) && 
      point.key?(:views) && 
      point[:views].is_a?(Numeric) && 
      point[:views] >= 0  # No negative views
    end
    
    Rails.logger.info "[Dashboard] 📊 🎯 Valid data points: #{valid_data_points.length} out of #{chart_data_array.length}"
    
    # Sort by date to ensure correct order, then sum views
    sorted_points = valid_data_points.sort_by { |point| point[:date] || Date.current }
    total_views = sorted_points.sum { |point| point[:views] }
    
    Rails.logger.info "[Dashboard] 📊 🎯 Calculated total views from chart: #{total_views}"
    Rails.logger.info "[Dashboard] 📊 🎯 Sample points: #{sorted_points.first(3).map { |p| { date: p[:date], views: p[:views], estimated: p[:estimated] } }}"
    
    total_views.to_i
  end

  # Calculate live subscriber metrics for the dashboard
  def calculate_live_subscriber_metrics(subscriptions)
    Rails.logger.info "[Dashboard] 🔴 Calculating live subscriber metrics for #{subscriptions.count} subscriptions"
    Rails.logger.info "[Dashboard] 🔴 Channel filtering - Selected: #{@selected_channel}, Channel IDs: #{@channel_ids}"
    
    total_subscribers = 0
    total_daily_gain = 0
    total_daily_loss = 0
    total_velocity = 0.0
    velocity_count = 0
    last_update = nil
    
    # Filter subscriptions based on channel selection (same logic as charts)
    # Use the already filtered @subscriptions which respects channel filtering
    filtered_subscriptions = subscriptions.where(platform: 'youtube').distinct
    
    Rails.logger.info "[Dashboard] 🔴 Filtered subscriptions count: #{filtered_subscriptions.count}"
    Rails.logger.info "[Dashboard] 🔴 Selected channel: #{@selected_channel}"
    
    filtered_subscriptions.each do |subscription|
      # Get live subscriber data from the subscription
      current_count = subscription.current_subscriber_count || 0
      daily_gain = subscription.daily_subscriber_gain || 0
      daily_loss = subscription.daily_subscriber_loss || 0
      velocity = subscription.hourly_subscriber_velocity || 0.0
      
      total_subscribers += current_count
      total_daily_gain += daily_gain
      total_daily_loss += daily_loss
      
      # Calculate average velocity across filtered channels
      if velocity != 0
        total_velocity += velocity
        velocity_count += 1
      end
      
      # Track most recent update time
      if subscription.subscriber_count_updated_at
        last_update = [last_update, subscription.subscriber_count_updated_at].compact.max
      end
      
      Rails.logger.info "[Dashboard] 🔴   #{subscription.account_name}: #{current_count} subs (+#{daily_gain}/-#{daily_loss} today, #{velocity}/hr)"
    end
    
    # Calculate average velocity
    avg_velocity = velocity_count > 0 ? (total_velocity / velocity_count).round(2) : 0.0
    
    Rails.logger.info "[Dashboard] 🔴 Filtered live subscribers: #{total_subscribers} (+#{total_daily_gain}/-#{total_daily_loss} today, #{avg_velocity}/hr avg)"
    
    {
      total_subscribers: total_subscribers,
      daily_gain: total_daily_gain,
      daily_loss: total_daily_loss,
      hourly_velocity: avg_velocity,
      last_update: last_update,
      channel_count: filtered_subscriptions.count,
      selected_channel: @selected_channel
    }
  end
  
  # Cache dashboard data for instant loading
  def cache_dashboard_data_for_instant_loading
    cache_key = "dashboard_instant_#{current_user.id}_#{params[:platform]}_#{params[:channel]}_#{params[:time_window]}"
    
    # Collect all instance variables that should be cached
    cacheable_data = {
      subscriptions: @subscriptions&.to_a,
      all_user_channels: @all_user_channels&.to_a,
      selected_platform: @selected_platform,
      selected_time_window: @selected_time_window,
      selected_channel: @selected_channel,
      channel_ids: @channel_ids,
      has_permanent_access: @has_permanent_access,
      dashboard_should_force_loading: @dashboard_should_force_loading,
      views_28: @views_28,
      watch_time: @watch_time,
      subs_28: @subs_28,
      revenue: @revenue,
      platform_stats: @platform_stats,
      chart_data: @chart_data,
      chart_labels: @chart_labels,
      kpi: @kpi,
      stats: @stats,
      filtered_platform_stats: @filtered_platform_stats,
      cache_timestamp: Time.current
    }
    
    # Cache for 10 minutes (will be refreshed in background if older than 5 minutes)
    Rails.cache.write(cache_key, cacheable_data, expires_in: 10.minutes)
    Rails.logger.info "[Dashboard] 💾 Cached dashboard data for instant loading (#{cache_key})"
  end
  
  # Trigger background refresh of dashboard data
  def trigger_background_dashboard_refresh
    # Schedule a background job to refresh the dashboard cache
    # Note: All keys must be strings for Sidekiq JSON serialization
    RefreshDashboardCacheJob.perform_in(5.seconds, current_user.id, {
      'platform' => params[:platform],
      'channel' => params[:channel],
      'time_window' => params[:time_window]
    })
    Rails.logger.info "[Dashboard] 🔄 Scheduled background dashboard cache refresh"
  end
end
