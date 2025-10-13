# frozen_string_literal: true

# DashboardController
# Purpose: Expose bootstrap UUID for client; render existing dashboard template without blocking.

class DashboardController < ApplicationController
  before_action :authenticate_user!

  def show
    # Ensure default query params are present
    if params[:period].blank? || params[:platform].blank?
      default_period = params[:period].presence || 'last_28'
      default_platform = params[:platform].presence || 'all'
      
      redirect_to dashboard_path(
        period: default_period,
        platform: default_platform,
        channel: params[:channel],
        sync_session_id: params[:sync_session_id],
        status: params[:status],
        bootstrap: params[:bootstrap]
      ) and return
    end
    
    @bootstrap_uuid = params[:bootstrap].presence
    
    # Get user's subscriptions and enqueue initial jobs if needed
    @subscriptions = current_user.subscriptions.active.includes(:youtube_daily_metrics, :daily_stats)
    
            # *** SMART JOB MANAGEMENT: Enqueue initial jobs if subscriptions need them ***
            subscriptions_needing_jobs = @subscriptions.select do |subscription|
              if subscription.platform == 'youtube'
                if subscription.needs_initial_jobs?
                  true
                elsif subscription.initial_jobs_enqueued?
                  # Check if jobs were enqueued but produced no actual video data
                  # (daily metrics might exist, but videos are what we need for Top Videos panel)
                  video_count = YoutubeVideo.where(
                    subscription_id: subscription.id
                  ).count
                  
                  Rails.logger.info "[Dashboard] 🔍 Subscription #{subscription.id} has #{video_count} videos"
                  
                  if video_count == 0
                    # Reset the flag so jobs can be re-enqueued
                    Rails.logger.warn "[Dashboard] ⚠️ Subscription #{subscription.id} has no videos despite jobs being marked as enqueued - resetting flag"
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
      Rails.logger.info "[Dashboard] 🚀 Enqueueing initial jobs for #{subscription_ids.size} subscriptions: #{subscription_ids}"
      
      begin
        # Use smart job manager for intelligent scheduling
        SmartYoutubeJobManager.schedule_initial_sync(
          current_user.id,
          subscription_ids,
          {
            'source' => 'dashboard_load',
            'has_cached_data' => false
          }
        )
        
        # Mark jobs as enqueued to prevent duplicates
        subscriptions_needing_jobs.each(&:mark_initial_jobs_enqueued!)
        
        Rails.logger.info "[Dashboard] ✅ Successfully scheduled jobs for #{subscription_ids.size} subscriptions"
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
    
    # Multi-account support: list all connected accounts
    @accounts = begin
      current_user.connected_accounts.order(created_at: :desc)
    rescue => e
      Rails.logger.warn("[Dashboard] Failed to load connected_accounts: #{e.message}")
      []
    end
    
    @active_account = if params[:account_id].present?
      @accounts.find_by(id: params[:account_id])
    else
      @accounts.first
    end
    
    # Presenter: SAFE defaults, no external calls. Use :: to avoid namespace collision.
    presenter_class = begin
      ::DashboardPresenter
    rescue NameError => e
      Rails.logger.error("[Dashboard] DashboardPresenter not found: #{e.message}")
      nil
    end

    if presenter_class
      begin
        presenter = presenter_class.new(
          user: current_user, 
          account: @active_account, 
          params: params.to_unsafe_h
        )
        @dashboard = presenter.to_h
      rescue => e
        Rails.logger.error("[Dashboard] Presenter instantiation failed: #{e.class} #{e.message}")
        @dashboard = fallback_dashboard_data
      end
    else
      @dashboard = fallback_dashboard_data
    end
    
    # Legacy safety guards for templates that still use @live_* variables
    @live_subscribers = @dashboard.dig(:kpis, :subscribers) || 0
    @live_views = @dashboard.dig(:kpis, :views_48h) || 0
    @est_rev_48h = @dashboard.dig(:kpis, :est_revenue_48h) || 0
    
    # Don't set KPI values on initial load - let JavaScript fetch real data via AJAX
    # This allows skeleton loaders to show while data is loading
    @kpi = nil
    
    # Calculate platform stats for Platform Insights panel
    # (@subscriptions already loaded earlier for job enqueueing)
    begin
      @platform_stats = calculate_platform_stats
      @filtered_platform_stats = calculate_filtered_platform_stats
      Rails.logger.info("[Dashboard] 📊 Platform stats calculated: #{@platform_stats}")
    rescue => e
      Rails.logger.error("[Dashboard] Failed to calculate platform stats: #{e.message}")
      @platform_stats = {}
      @filtered_platform_stats = {}
    end
    
    # Variables for platform insights partial
    @stats = {}
    @analytics_data = {}
    @selected_platform = nil
    @selected_time_window = '28'
    
    # Never raise if params include odd keys during OAuth redirect
    @channel = params[:channel]
    @sync_session_id = params[:sync_session_id]
    @status = params[:status]
    
    # Enqueue bootstrap job if UUID is present (from OAuth v2 callback)
    if @bootstrap_uuid && defined?(OAUTH_V2_PIPELINE) && OAUTH_V2_PIPELINE
      BootstrapYoutubeDataJob.perform_later(
        user_id: current_user.id,
        bootstrap_uuid: @bootstrap_uuid
      )
      Rails.logger.info("[Dashboard] Enqueued BootstrapYoutubeDataJob for user=#{current_user.id} uuid=#{@bootstrap_uuid}")
    end
    
    Rails.logger.info("[Dashboard] Rendered (blank_state=#{@dashboard[:blank_state]}, account=#{@active_account&.id})")
    
    render "pages/dashboard"
  rescue => e
    Rails.logger.error("[Dashboard] Critical error in show: #{e.class} #{e.message}\n#{e.backtrace.first(5).join("\n")}")
    @dashboard = fallback_dashboard_data
    @live_subscribers = 0
    @live_views = 0
    @kpi = nil  # Let JavaScript fetch real data
    @platform_stats = {}
    @filtered_platform_stats = {}
    @stats = {}
    @analytics_data = {}
    @selected_platform = nil
    @selected_time_window = '28'
    render "pages/dashboard"
  end

  private

  def fallback_dashboard_data
    {
      current_user_id: current_user&.id,
      account_id: nil,
      account_platform: "unknown",
      kpis: { subscribers: 0, views_48h: 0, est_revenue_48h: 0 },
      charts: { views_over_time: [] },
      blank_state: true,
      sync: { 
        status: params[:status].presence || "idle", 
        id: params[:sync_session_id] 
      }
    }
  end
  
  # Calculate platform stats (current metrics only)
  def calculate_platform_stats
    platform_stats = {}
    
    @subscriptions.find_each do |subscription|
      platform = subscription.platform
      latest_metrics = subscription.youtube_daily_metrics.order(analytics_date: :desc).first
      latest_stat = subscription.daily_stats.recent.first
      
      if latest_metrics
        platform_stats[platform] = {
          views: latest_metrics.views || 0,
          followers: latest_metrics.subscribers || 0,
          revenue: latest_metrics.revenue&.to_f || 0,
          watch_time_hours: (latest_metrics.watch_time_minutes || 0) / 60.0
        }
      elsif latest_stat
        platform_stats[platform] = {
          views: latest_stat.views || 0,
          followers: latest_stat.followers || 0,
          revenue: latest_stat.revenue || 0,
          watch_time_hours: 0
        }
      else
        platform_stats[platform] = { views: 0, followers: 0, revenue: 0, watch_time_hours: 0 }
      end
    end
    
    platform_stats
  end
  
  # Calculate filtered platform stats for the last 28 days (matches chart timeframe)
  def calculate_filtered_platform_stats
    return {} unless @subscriptions&.any?
    
    platform_stats = {}
    # Use SAME date calculation as chart API (28 days total including today)
    range_end = Date.current
    range_start = range_end - 27.days  # Today + 27 days back = 28 days total
    
    Rails.logger.info "[Dashboard] 📊 Calculating filtered platform stats - Date range: #{range_start} to #{range_end} (28 days, same as chart API)"
    
    @subscriptions.each do |subscription|
      platform = subscription.platform
      platform_stats[platform] ||= {
        views: 0,
        followers: 0,
        revenue: 0,
        watch_time_hours: 0,
        net_subscribers: 0
      }
      
      if platform == 'youtube'
        # Use SAME logic as chart API - directly query database including estimated data
        metrics = YoutubeDailyMetric.where(
          subscription_id: subscription.id,
          analytics_date: range_start..range_end
        ).order(:analytics_date)
        
        # Sum ALL views including estimated (same as chart API does)
        daily_totals = {}
        daily_estimated = {}
        
        metrics.each do |metric|
          date = metric.analytics_date
          daily_totals[date] ||= 0
          daily_totals[date] += (metric.views || 0)
          
          # Track estimated status (api_status='estimated' or 'missing')
          is_estimated = metric.api_status.in?(['estimated', 'missing'])
          daily_estimated[date] = true if is_estimated
        end
        
        total_views = daily_totals.values.sum
        estimated_count = daily_estimated.keys.length
        
        Rails.logger.info "[Dashboard] 📊 Total metrics records: #{metrics.count}, estimated dates: #{estimated_count}"
        Rails.logger.info "[Dashboard] 📊 Total views calculated: #{total_views} (same method as chart API)"
        
        total_watch_minutes = metrics.sum(:watch_time_minutes) || 0
        total_watch_hours = (total_watch_minutes / 60.0).round(1)
        
        # Get net subscribers change
        first_metric = metrics.order(:analytics_date).first
        last_metric = metrics.order(:analytics_date).last
        net_subs_change = 0
        if first_metric && last_metric && first_metric.subscribers && last_metric.subscribers
          net_subs_change = last_metric.subscribers - first_metric.subscribers
        end
        
        platform_stats[platform][:views] += total_views
        platform_stats[platform][:watch_time_hours] += total_watch_hours
        platform_stats[platform][:net_subscribers] += net_subs_change
        platform_stats[platform][:followers] = net_subs_change
        
        Rails.logger.info "[Dashboard] 📊 YouTube #{subscription.account_name}: #{total_views} views (with estimates), #{total_watch_hours}h watch time"
      else
        # Other platforms
        stats = subscription.daily_stats.where(date: range_start..range_end)
        total_views = stats.sum(:views) || 0
        total_followers = stats.sum(:followers) || 0
        total_revenue = stats.sum(:revenue) || 0
        
        platform_stats[platform][:views] += total_views
        platform_stats[platform][:followers] += total_followers
        platform_stats[platform][:revenue] += total_revenue
        
        Rails.logger.info "[Dashboard] 📊 #{platform.capitalize}: #{total_views} views"
      end
    end
    
    Rails.logger.info "[Dashboard] 📊 Final filtered platform stats: #{platform_stats}"
    platform_stats
  end
end


