module Api
  module V1
    class YoutubeDailyMetricsController < ApplicationController
      before_action :authenticate_user!
      before_action :ensure_youtube_token_fresh
      skip_before_action :ensure_youtube_token_fresh, if: -> { demo_mode_active? }

      # GET /api/v1/youtube_daily_metrics
      def index
        multi_channel = params[:multi_channel] == 'true'
        
        if multi_channel
          multi_channel_index
        else
          single_channel_index
        end
      end
      
      private
      
      def multi_channel_index
        Rails.logger.info "[YT::MultiChannelAPI] Fetching multi-channel data for user #{current_user&.id}"
        
        begin
          # Get multi-channel data from service
          multi_data = YoutubeDailyMetricsService.get_multi_channel_data_with_estimates(current_user)
          
          # Define modern color palette for channels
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
          
          # Format data for chart
          formatted_channels = {}
          channel_index = 0
          
          multi_data[:channels].each do |channel_name, channel_data|
            color_scheme = channel_colors[channel_index % channel_colors.length]
            
            formatted_channels[channel_name] = {
              data: channel_data.map { |d| 
                { 
                  date: d[:date].to_s, 
                  views: d[:views] || 0, 
                  estimated: d[:estimated],
                  subscription_id: d[:subscription_id]
                } 
              },
              colors: color_scheme,
              subscription_id: channel_data.first&.dig(:subscription_id)
            }
            
            channel_index += 1
          end
          
          # Calculate summary metrics across all channels
          total_views = multi_data[:aggregated].sum { |d| d[:views] || 0 }
          
          # Calculate previous period for comparison
          days = 28
          start_date = Date.yesterday - (days - 1).days
          prev_start = start_date - days.days
          prev_end = start_date - 1.day
          
          prev_total_views = YoutubeDailyMetric
            .joins(:subscription)
            .where(subscriptions: { user_id: current_user.id, platform: 'youtube', active: true })
            .where(analytics_date: prev_start..prev_end)
            .sum(:views)
          
          summary_hash = {
            views: { total: total_views, change: calculate_change(total_views, prev_total_views) },
            watch_time: { total: 0, change: 0 },
            subscribers: { total: 0, change: 0 },
            revenue: { total: 0, change: 0 }
          }
          
          render json: {
            success: true,
            multi_channel: true,
            channels: formatted_channels,
            aggregated_metrics: multi_data[:aggregated].map { |d| 
              { 
                date: d[:date].to_s, 
                views: d[:views] || 0, 
                estimated: d[:estimated] 
              } 
            },
            summary: summary_hash,
            channel_count: multi_data[:channels].keys.count
          }
          
        rescue => e
          Rails.logger.error "[YT::MultiChannelAPI] Error: #{e.message}"
          Rails.logger.error "[YT::MultiChannelAPI] Backtrace: #{e.backtrace.first(5).join('\n')}"
          
          render json: { 
            success: false, 
            error: 'Failed to fetch multi-channel data',
            multi_channel: true,
            channels: {},
            aggregated_metrics: [],
            summary: {
              views: { total: 0, change: 0 },
              watch_time: { total: 0, change: 0 },
              subscribers: { total: 0, change: 0 },
              revenue: { total: 0, change: 0 }
            },
            channel_count: 0
          }, status: 500
        end
      end
      
      def single_channel_index
        Rails.logger.info "[YT::SingleChannelAPI] Channel param: #{params[:channel]}"
        
        # Determine if we're viewing a specific channel
        channel_param = params[:channel]
        specific_channel_id = nil
        
        if channel_param.present? && channel_param != 'all'
          specific_channel_id = channel_param.to_i
          Rails.logger.info "[YT::SingleChannelAPI] Filtering for specific channel: #{specific_channel_id}"
        end
        
        # Demo mode override - Check user preference first, then global setting
        if demo_mode_active?
          Rails.logger.info "[YT::ChartAPI] Using demo data for user ##{current_user.id}"
          days = 28
          end_date = Date.yesterday
          start_date = end_date - (days - 1).days
          # Scope to demo trackings if 'source' column exists, otherwise use all records
          demo_scope = if DailyViewTracking.column_names.include?('source')
                          DailyViewTracking.where(source: 'demo')
                        else
                          DailyViewTracking.all
                        end
          trackings = demo_scope.where(tracked_date: start_date..end_date).order(:tracked_date)
          metrics_array = trackings.map { |t| { date: t.tracked_date.to_s, views: t.total_views || 0, estimated: false } }
          total_views = metrics_array.sum { |m| m[:views] }
          prev_start = start_date - days.days
          prev_end = start_date - 1.day
          prev_total_views = demo_scope.where(tracked_date: prev_start..prev_end).sum(&:total_views)
          total_watch_time = 0
          total_revenue = trackings.sum(&:estimated_revenue).to_f
          total_subscribers = trackings.last&.total_subscribers || 0
          prev_subs = demo_scope.where(tracked_date: prev_start..prev_end).order(:tracked_date).first&.total_subscribers || 0
          subs_change = total_subscribers - prev_subs
          render json: {
            success: true,
            metrics: metrics_array,
            summary: {
              views:     { total: total_views, change: calculate_change(total_views, prev_total_views) },
              watch_time:{ total: total_watch_time, change: 0 },
              subscribers:{ total: total_subscribers, change: subs_change },
              revenue:   { total: total_revenue, change: 0 }
            }
          } and return
        end
        Rails.logger.info "[YT::ChartAPI] Fetching real chart data for user #{current_user&.id}"
        begin
          days = 28
          end_date = Date.yesterday
          start_date = end_date - (days - 1).days

          # Use new method with estimates - handle both single channel and multi-channel
          if specific_channel_id
            # Get single channel data with preserved colors from multi-channel sorting
            service_data = YoutubeDailyMetricsService.get_single_channel_data_with_estimates(current_user, specific_channel_id)
            metrics_array = service_data[:metrics].map { |m| { date: m[:date].to_s, views: m[:views] || 0, estimated: m[:estimated] } }
            channel_color = service_data[:color] # Preserve original color from multi-channel view
          else
            # Get all channels combined (legacy behavior)
            service_data = YoutubeDailyMetricsService.get_last_28_days_with_estimates(current_user)
            metrics_array = service_data.map { |m| { date: m[:date].to_s, views: m[:views] || 0, estimated: m[:estimated] } }
            channel_color = nil
          end

          # Check if we actually have data (don't fallback just because values are zero)
          needs_fallback = metrics_array.empty?
          if needs_fallback
            stats = DailyStat.joins(:subscription)
                            .where(subscriptions: { user_id: current_user.id, platform: 'youtube', active: true })
                            .where(date: start_date..end_date)
                            .order(:date)
            unless stats.empty?
              fallback = (start_date..end_date).map do |d|
                stat = stats.find { |s| s.date == d }
                { date: d.to_s, views: stat&.views.to_i, estimated: true }
              end
              metrics_array = fallback

              total_views = metrics_array.sum { |m| m[:views] }
              prev_total_views = DailyStat.joins(:subscription)
                                          .where(subscriptions: { user_id: current_user.id, platform: 'youtube', active: true })
                                          .where(date: (start_date - days)..(start_date - 1))
                                          .sum(:views)

              summary_hash = {
                views: { total: total_views, change: calculate_change(total_views, prev_total_views) },
                watch_time: { total: 0, change: 0 },
                subscribers: { total: 0, change: 0 },
                revenue: { total: 0, change: 0 }
              }
            end
          end
          summary_hash ||= {
            views: { total: metrics_array.sum { |m| m[:views] }, change: 0 },
            watch_time: { total: 0, change: 0 },
            subscribers: { total: 0, change: 0 },
            revenue: { total: 0, change: 0 }
          }

          response_data = {
            success: true,
            metrics: metrics_array,
            summary: summary_hash
          }
          
          # Add channel-specific data if viewing a single channel
          if specific_channel_id && channel_color
            response_data[:single_channel] = true
            response_data[:channel_id] = specific_channel_id
            response_data[:channel_color] = channel_color
          end
          
          render json: response_data
        rescue => e
          Rails.logger.error "[YT::ChartAPI] Error: #{e.class} - #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          render json: { success: false, error: "Failed to load chart data: #{e.message}" }, status: 500
        end
      end

      # POST /api/v1/youtube_daily_metrics/refresh
      def refresh
        # Check if this is a subscription-specific refresh
        target_subscription = nil
        if params[:subscription_id].present?
          target_subscription = current_user.subscriptions.find_by(id: params[:subscription_id])
          unless target_subscription
            render json: { success: false, error: 'Subscription not found or not accessible.' }, status: 404 and return
          end
        end
        
        # Rate limit: 2 refreshes per user per day (unlimited for admin)
        # For subscription-specific refreshes, use separate rate limiting
        cache_key = if target_subscription
                      "yt_refresh_count_sub_#{target_subscription.id}_#{Date.current}"
                    else
                      "yt_refresh_count_#{current_user.id}_#{Date.current}"
                    end
        
        if !current_user.admin?
          count = Rails.cache.read(cache_key).to_i
          limit = target_subscription ? 5 : 2  # Allow more refreshes for individual channels
          if count >= limit
            render json: { success: false, error: "You have reached the maximum number of refreshes for today. Please try again tomorrow." }, status: 429 and return
          else
            Rails.cache.write(cache_key, count + 1, expires_in: 24.hours)
          end
        end
        
        begin
          if target_subscription
            # Subscription-specific refresh
            Rails.logger.info "[YT::Refresh] Starting subscription-specific refresh for subscription #{target_subscription.id} (#{target_subscription.account_name})"
            
            # Clear estimates for this specific subscription only
            end_date = Date.yesterday
            start_date = end_date - 27.days
            
            YoutubeDailyMetric.where(
              subscription_id: target_subscription.id,
              analytics_date: start_date..end_date,
              api_status: 'estimated'
            ).delete_all
            
            Rails.logger.info "[YT::Refresh] Cleared estimated metrics for subscription #{target_subscription.id}, date range #{start_date} to #{end_date}"
            
            # Trigger subscription-specific background job
            ::FetchYoutubeAnalyticsJob.perform_async(current_user.id, nil, target_subscription.id)
            
            render json: { 
              success: true, 
              message: "Started refreshing data for #{target_subscription.account_name}. This may take a few minutes.",
              subscription_id: target_subscription.id,
              subscription_name: target_subscription.account_name,
              type: 'subscription_refresh'
            }
          else
            # Full user refresh (existing behavior)
            # Create job status record
            job_status = YoutubeAnalyticsRefreshJob.create_for_user(current_user)
            Rails.logger.info "[YT::Refresh] Created job status ##{job_status.id} for user ##{current_user.id}"
            
            # Clear previous estimates to allow for fresh re-estimation
            Rails.logger.info "[YT::Refresh] Clearing previous estimates for user ##{current_user.id}"
            end_date = Date.yesterday
            start_date = end_date - 27.days
            
            # Clear estimated metrics to force fresh calculation
            YoutubeDailyMetric.where(
              user_id: current_user.id,
              analytics_date: start_date..end_date,
              api_status: 'estimated'
            ).delete_all
            
            Rails.logger.info "[YT::Refresh] Cleared estimated metrics for date range #{start_date} to #{end_date}"
            
            # Trigger background job with job status ID - this will refresh official data
            # and automatically trigger re-estimation for missing dates
            ::FetchYoutubeAnalyticsJob.perform_async(current_user.id, job_status.id)
            
            render json: { 
              success: true, 
              job_id: job_status.id,
              message: 'YouTube analytics refresh triggered! Clearing estimates and fetching fresh data...',
              type: 'full_refresh'
            }
          end
        rescue => e
          Rails.logger.error "Refresh error: #{e.message}"
          render json: { 
            success: false, 
            error: 'Failed to trigger refresh. Please try again.' 
          }, status: 500
        end
      end

      def refresh_status
        job_status = YoutubeAnalyticsRefreshJob.find_by(id: params[:job_id], user: current_user)
        
        unless job_status
          render json: { success: false, error: 'Job not found' }, status: 404 and return
        end
        
        render json: {
          success: true,
          status: job_status.status,
          message: job_status.message,
          completed: job_status.completed?
        }
      end

      private

      def ensure_youtube_token_fresh
        return if demo_mode_active?
        
        # For API endpoints that might work on specific channels,
        # refresh all active YouTube subscriptions to be safe
        current_user.subscriptions.active.where(platform: 'youtube').each do |sub|
          YoutubeAuth.ensure_fresh_token_for(sub)
        end
      end

      # Check if demo mode should be active
      # Prioritize user preference over global setting
      def demo_mode_active?
        # If user explicitly disabled demo mode, respect that choice
        # Handle case where demo_mode column doesn't exist yet
        if current_user&.respond_to?(:demo_mode) && current_user&.has_attribute?(:demo_mode)
          return false if current_user.demo_mode == false
        end
        
        # Otherwise, use global demo mode setting or user preference
        current_user&.demo_mode? || DemoMode.enabled?
      end

      def calculate_change(current, previous)
        return 0 if previous.nil? || previous.zero?
        (((current - previous) / previous.to_f) * 100).round
      end
    end
  end
end 