module Api
  module V1
    class YoutubeDailyMetricsController < ApplicationController
      before_action :authenticate_user!
      before_action :ensure_youtube_token_fresh
      skip_before_action :ensure_youtube_token_fresh, if: -> { demo_mode_active? }

      # GET /api/v1/youtube_daily_metrics
      def index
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

          # Use new method with estimates
          service_data = YoutubeDailyMetricsService.get_last_28_days_with_estimates(current_user)
          metrics_array = service_data.map { |m| { date: m[:date].to_s, views: m[:views] || 0, estimated: m[:estimated] } }

          # Check if we actually have non-zero data
          needs_fallback = metrics_array.empty? || metrics_array.all? { |m| m[:views].to_i.zero? }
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

          render json: {
            success: true,
            metrics: metrics_array,
            summary: summary_hash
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
        
        begin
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
            message: 'YouTube analytics refresh triggered! Clearing estimates and fetching fresh data...' 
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
        return if demo_mode_active?
        YoutubeAuth.ensure_fresh_token(current_user)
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