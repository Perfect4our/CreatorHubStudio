module Api
  module V1
    class PlatformInsightsController < ApplicationController
      before_action :authenticate_user!
      
      # GET /api/v1/platform_insights
      def index
        Rails.logger.info "[Platform::API] Fetching platform insights for user #{current_user&.id}"
        Rails.logger.info "[Platform::API] Channel param: #{params[:channel]}"
        
        begin
          # Use the same filtering logic as the dashboard
          setup_dashboard_filtering
          calculate_filtered_stats
          
          # Render the platform insights partial with updated data
          html = render_to_string(
            partial: "shared/platform_insights_content",
            locals: {
              selected_platform: @selected_platform,
              stats: @stats,
              platform_stats: @platform_stats,
              filtered_platform_stats: @filtered_platform_stats,
              analytics_data: @analytics_data,
              time_window: @selected_time_window
            }
          )
          
          render json: {
            success: true,
            html: html,
            channel: params[:channel] || 'all',
            stats_summary: @filtered_platform_stats
          }
          
        rescue => e
          Rails.logger.error "[Platform::API] Error: #{e.class} - #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          render json: { success: false, error: "Failed to load platform insights: #{e.message}" }, status: 500
        end
      end
      
      private
      
      def setup_dashboard_filtering
        # Use the same logic as PagesController#load_dashboard_data
        @subscriptions = current_user.subscriptions.active.includes(:daily_stats, :daily_view_trackings)
        
        # Platform filtering
        raw_platform = params[:platform].to_s.strip.downcase
        valid_platforms = ['', 'youtube', 'tiktok', 'all']
        @selected_platform = if valid_platforms.include?(raw_platform)
                              raw_platform == 'all' ? '' : raw_platform
                            else
                              'youtube'  # Default fallback
                            end
        
        if @selected_platform.present?
          @subscriptions = @subscriptions.where(platform: @selected_platform)
        end
        
        # Channel filtering
        channel_param = params[:channel]
        if channel_param == 'all' || channel_param.blank?
          @channel_ids = current_user.subscriptions.active.pluck(:id)
          @selected_channel = 'all'
        else
          @channel_ids = [channel_param.to_i]
          @selected_channel = channel_param.to_i
          @selected_subscription = current_user.subscriptions.active.find_by(id: @selected_channel)
        end
        
        @subscriptions = @subscriptions.where(id: @channel_ids)
        
        # Time window
        @selected_time_window = params[:time_window] || params[:period] || '28'
        
        # Set date range
        case @selected_time_window
        when '7'
          @range_start = 7.days.ago.to_date
          @range_end = Date.yesterday
        when '28'
          @range_start = 28.days.ago.to_date
          @range_end = Date.yesterday
        when '90'
          @range_start = 90.days.ago.to_date
          @range_end = Date.yesterday
        else
          @range_start = 28.days.ago.to_date
          @range_end = Date.yesterday
        end
        
        Rails.logger.info "[Platform::API] 📊 Filtering - Channel: #{@selected_channel}, Platform: #{@selected_platform}, Date range: #{@range_start} to #{@range_end}"
      end
      
      def calculate_filtered_stats
        # Calculate basic stats
        @stats = {}
        @platform_stats = {}
        @analytics_data = {}
        
        # Calculate filtered platform stats using the same method as dashboard
        @filtered_platform_stats = calculate_filtered_platform_stats_for_api
      end
      
      def calculate_filtered_platform_stats_for_api
        return {} unless @subscriptions&.any?
        
        platform_stats = {}
        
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
            platform_stats[platform][:followers] = net_subs_change # Use net subscribers as followers
            
          else
            # Use DailyStat for other platforms
            stats = subscription.daily_stats.where(date: @range_start..@range_end)
            
            total_views = stats.sum(:views) || 0
            total_followers = stats.sum(:followers) || 0
            total_revenue = stats.sum(:revenue) || 0
            
            platform_stats[platform][:views] += total_views
            platform_stats[platform][:followers] += total_followers
            platform_stats[platform][:revenue] += total_revenue
          end
          
          if subscription.enable_realtime
            platform_stats[platform][:realtime_enabled] = true
          end
        end
        
        platform_stats
      end
    end
  end
end