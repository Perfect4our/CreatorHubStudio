module Api
  module V1
    class YoutubeDailyMetricsController < ApplicationController
      before_action :authenticate_user!
      before_action :ensure_youtube_token_fresh

      # GET /api/v1/youtube_daily_metrics
      def index
        Rails.logger.info "[YT::ChartAPI] Fetching chart data for user #{current_user&.id}"
        begin
          days = 28
          end_date = Date.yesterday
          start_date = end_date - (days - 1).days

          # Use new method with estimates
          metrics_array = YoutubeDailyMetricsService.get_last_28_days_with_estimates(current_user).map do |m|
            { date: m[:date].to_s, views: m[:views] || 0, estimated: m[:estimated] }
          end

          # For summary, use the same data
          total_views = metrics_array.sum { |m| m[:views] || 0 }
          total_watch_time = 0 # Placeholder, update if you want to estimate
          total_revenue = 0    # Placeholder, update if you want to estimate
          total_subscribers = 0 # Placeholder, update if you want to estimate

          # Fetch previous period metrics for comparison (still use analytics only for now)
          prev_start_date = start_date - days.days
          prev_end_date   = start_date - 1.day
          prev_metrics_scope = YoutubeDailyMetric.where(user: current_user, analytics_date: prev_start_date..prev_end_date)

          prev_total_views = prev_metrics_scope.sum(:views)
          prev_total_watch_time = prev_metrics_scope.sum(:watch_time_hours)
          prev_total_revenue = prev_metrics_scope.sum(:revenue)
          prev_total_subscribers = prev_metrics_scope.sum(:subscribers)

          render json: {
            success: true,
            metrics: metrics_array,
            summary: {
              views: { total: total_views, change: calculate_change(total_views, prev_total_views) },
              watch_time: { total: total_watch_time.round(1), change: calculate_change(total_watch_time, prev_total_watch_time) },
              subscribers: { total: total_subscribers, change: calculate_change(total_subscribers, prev_total_subscribers) },
              revenue: { total: total_revenue, change: calculate_change(total_revenue, prev_total_revenue) }
            }
          }
        rescue => e
          Rails.logger.error "[YT::ChartAPI] Error: #{e.class} - #{e.message}"
          Rails.logger.error e.backtrace.join("\n")
          render json: { success: false, error: "Failed to load chart data: #{e.message}" }, status: 500
        end
      end

      # POST /api/v1/youtube_daily_metrics/refresh
      def refresh
        # Rate limit: 2 refreshes per user per day (unlimited for admin)
        if !current_user.admin?
          cache_key = "yt_refresh_count_#{current_user.id}_#{Date.current}"
          count = Rails.cache.read(cache_key).to_i
          if count >= 2
            render json: { success: false, error: 'You have reached the maximum number of refreshes for today. Please try again tomorrow.' }, status: 429 and return
          else
            Rails.cache.write(cache_key, count + 1, expires_in: 24.hours)
          end
        end
        
        # Create job status record
        begin
          job_status = YoutubeAnalyticsRefreshJob.create_for_user(current_user)
          Rails.logger.info "[YT::Refresh] Created job status ##{job_status.id} for user ##{current_user.id}"
          
          # Trigger background job with job status ID
          ::FetchYoutubeAnalyticsJob.perform_async(current_user.id, job_status.id)
          
          render json: { 
            success: true, 
            job_id: job_status.id,
            message: 'YouTube analytics refresh triggered! Data will be updated shortly.' 
          }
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
        YoutubeAuth.ensure_fresh_token(current_user)
      end

      def calculate_change(current, previous)
        return 0 if previous.nil? || previous.zero?
        (((current - previous) / previous.to_f) * 100).round
      end
    end
  end
end 