module Api
  module V1
    class DashboardController < ApplicationController
      before_action :authenticate_user!
      
      # GET /api/v1/dashboard/kpi_summary
      def kpi_summary
        Rails.logger.info "[Dashboard::API] 📊 KPI summary request for user #{current_user.id}"
        
        begin
          # Use 28-day period for KPI summary
          period = params[:period] || '28'
          channel = params[:channel] || 'all'
          
          setup_dashboard_filtering(period, channel)
          
          # Calculate KPIs
          kpis = calculate_kpis_for_period(@days_count)
          
          render json: {
            success: true,
            kpi: kpis,
            period: period,
            timestamp: Time.current.iso8601
          }
          
        rescue => e
          Rails.logger.error "[Dashboard::API] ❌ Error fetching KPI summary: #{e.class} - #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          
          render json: { 
            success: false, 
            error: "Failed to fetch KPI summary: #{e.message}"
          }, status: 500
        end
      end

      # POST /api/v1/dashboard/update_period
      def update_period
        period = params[:period] || '28'
        channel = params[:channel] || 'all'
        
        Rails.logger.info "[Dashboard::API] 🕐 Period change request: #{period} (channel: #{channel})"
        
        begin
          # Setup filtering logic (same as PagesController)
          setup_dashboard_filtering(period, channel)
          
          # For 7 days, filter existing 28-day data (super fast, no API calls)
          if period == '7'
            result = handle_seven_day_filter
          else
            # For longer periods, use efficient cached data fetching
            result = handle_longer_period(period)
          end
          
          render json: {
            success: true,
            period: period,
            channel: channel,
            data: result,
            cached: result[:cached] || false,
            timestamp: Time.current.iso8601
          }
          
        rescue => e
          Rails.logger.error "[Dashboard::API] ❌ Error updating period: #{e.class} - #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          
          render json: { 
            success: false, 
            error: "Failed to update dashboard period: #{e.message}",
            period: period 
          }, status: 500
        end
      end
      
      private
      
      def setup_dashboard_filtering(period, channel)
        @subscriptions = current_user.subscriptions.active.includes(:daily_stats, :daily_view_trackings)
        
        # Platform filtering (always YouTube for now)
        @selected_platform = 'youtube'
        @subscriptions = @subscriptions.where(platform: @selected_platform)
        
        # Channel filtering
        if channel == 'all' || channel.blank?
          @channel_ids = current_user.subscriptions.active.pluck(:id)
          @selected_channel = 'all'
        elsif channel == 'total'
          # Total mode: combine all channels but show as single aggregated line
          @channel_ids = current_user.subscriptions.active.pluck(:id)
          @selected_channel = 'total'
        else
          @channel_ids = [channel.to_i]
          @selected_channel = channel.to_i
          @selected_subscription = current_user.subscriptions.active.find_by(id: @selected_channel)
        end
        
        @subscriptions = @subscriptions.where(id: @channel_ids)
        
        # Set date ranges based on period
        case period
        when '7'
          @range_start = 7.days.ago.to_date
          @range_end = Date.yesterday
          @days_count = 7
        when '28'
          @range_start = 28.days.ago.to_date
          @range_end = Date.yesterday
          @days_count = 28
        when '90'
          @range_start = 90.days.ago.to_date
          @range_end = Date.yesterday
          @days_count = 90
        when '365'
          @range_start = 365.days.ago.to_date
          @range_end = Date.yesterday
          @days_count = 365
        when '2025'
          @range_start = Date.new(2025, 1, 1)
          @range_end = Date.current
          @days_count = (@range_end - @range_start).to_i + 1
        when '2024'
          @range_start = Date.new(2024, 1, 1)
          @range_end = Date.new(2024, 12, 31)
          @days_count = (@range_end - @range_start).to_i + 1
        else
          @range_start = 28.days.ago.to_date
          @range_end = Date.yesterday
          @days_count = 28
        end
        
        Rails.logger.info "[Dashboard::API] 📊 Period setup: #{period} days, range: #{@range_start} to #{@range_end}"
      end
      
      def handle_seven_day_filter
        Rails.logger.info "[Dashboard::API] ⚡ Fast 7-day filter using existing 28-day data"
        
        # Get existing 28-day data and filter to last 7 days
        chart_data = YoutubeDailyMetricsService.get_period_with_estimates(current_user, 28, @selected_channel)
        
        # Filter to last 7 days
        seven_day_data = if chart_data.is_a?(Hash) && chart_data[:type] == 'multi_channel'
          # Multi-channel data
          filtered_channels = {}
          chart_data[:channels].each do |channel_name, channel_data|
            filtered_channels[channel_name] = channel_data.last(7)
          end
          
          {
            type: 'multi_channel',
            channels: filtered_channels,
            aggregated: chart_data[:aggregated].last(7)
          }
        else
          # Single channel data
          chart_data.last(7)
        end
        
        # Calculate KPIs for 7-day period
        kpis = calculate_kpis_for_period(7)
        
        {
          chart_data: seven_day_data,
          kpis: kpis,
          platform_stats: calculate_platform_stats_for_period(7),
          cached: true, # This uses existing data, so it's effectively cached
          fast_filter: true
        }
      end
      
      def handle_longer_period(period)
        Rails.logger.info "[Dashboard::API] 🔄 Fetching #{period}-period data with caching"
        
        days_count = case period
                    when '90' then 90
                    when '365' then 365
                    when '2025' then (@range_end - @range_start).to_i + 1
                    when '2024' then (@range_end - @range_start).to_i + 1
                    else 28
                    end
        
        # Check cache first with versioned key for performance optimizations
        cache_key = "dashboard_v2_#{current_user.id}_#{period}_#{Date.current.strftime('%Y%m%d')}"
        cached_result = Rails.cache.read(cache_key)
        
        if cached_result
          Rails.logger.info "[Dashboard::API] ✅ Using cached data for #{period}-day period"
          return cached_result.merge(cached: true)
        end
        
        # Fetch fresh data with channel mode
        chart_data = YoutubeDailyMetricsService.get_period_with_estimates(current_user, days_count, @selected_channel)
        kpis = calculate_kpis_for_period(days_count)
        platform_stats = calculate_platform_stats_for_period(days_count)
        
        result = {
          chart_data: chart_data,
          kpis: kpis,
          platform_stats: platform_stats,
          cached: false
        }
        
        # Cache the result for 4 hours (increased from 2 hours) with race condition protection
        Rails.cache.write(cache_key, result, expires_in: 4.hours, race_condition_ttl: 60.seconds)
        
        Rails.logger.info "[Dashboard::API] 💾 Cached #{period}-day data for user #{current_user.id}"
        result
      end
      
      def calculate_kpis_for_period(days_count)
        total_views = 0
        total_watch_hours = 0
        total_subs = 0
        total_revenue = 0
        
        @subscriptions.each do |subscription|
          if subscription.platform == 'youtube'
            # Use per-channel estimation for consistency
            chart_data_with_estimates = YoutubeDailyMetricsService.get_period_with_estimates_for_subscription(subscription, days_count)
            period_views = chart_data_with_estimates.sum { |point| point[:views] || 0 }
            
            # Get other metrics from database
            metrics = YoutubeDailyMetric.where(
              subscription_id: subscription.id,
              analytics_date: @range_start..@range_end
            )
            
            period_watch_minutes = metrics.sum(:watch_time_minutes) || 0
            period_watch_hours = (period_watch_minutes / 60.0).round(1)
            period_revenue = metrics.sum(:revenue) || 0
            
            # Calculate subscriber change
            first_metric = metrics.order(:analytics_date).first
            last_metric = metrics.order(:analytics_date).last
            period_subs = 0
            if first_metric&.subscribers && last_metric&.subscribers
              period_subs = last_metric.subscribers - first_metric.subscribers
            end
            
            total_views += period_views
            total_watch_hours += period_watch_hours
            total_subs += period_subs
            total_revenue += period_revenue
          end
        end
        
        {
          views: total_views.to_i,
          watch_hours: total_watch_hours.round(1),
          subs: total_subs.to_i,
          revenue: total_revenue.round(2)
        }
      end
      
      def calculate_platform_stats_for_period(days_count)
        platform_stats = { 'youtube' => { views: 0, followers: 0, revenue: 0, watch_time_hours: 0, net_subscribers: 0 } }
        
        @subscriptions.each do |subscription|
          if subscription.platform == 'youtube'
            # Use per-channel estimation for consistency
            chart_data_with_estimates = YoutubeDailyMetricsService.get_period_with_estimates_for_subscription(subscription, days_count)
            total_views = chart_data_with_estimates.sum { |point| point[:views] || 0 }
            
            platform_stats['youtube'][:views] += total_views
          end
        end
        
        platform_stats
      end
    end
  end
end