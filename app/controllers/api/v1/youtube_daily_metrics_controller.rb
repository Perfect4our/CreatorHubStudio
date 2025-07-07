module Api
  module V1
    class YoutubeDailyMetricsController < ApplicationController
      before_action :authenticate_user!
      before_action :ensure_youtube_token_fresh

      # GET /api/v1/youtube_daily_metrics
      def index
        days = (params[:days] || 28).to_i

        # Ensure we have fresh data & fill gaps
        metrics_scope = YoutubeDailyMetricsService.new(current_user).get_last_28_days
        # Service guarantees yesterday..28 days ago, but double-check length
        end_date = Date.yesterday
        start_date = end_date - (days - 1).days

        metrics_map = metrics_scope.index_by(&:analytics_date)

        metrics_array = (start_date..end_date).map do |date|
          m = metrics_map[date]
          {
            date: date,
            views: m&.views,
            watch_time: m&.watch_time_hours,
            subscribers: m&.subscribers,
            revenue: m&.revenue,
            status: m&.api_status || 'missing',
            data_unavailable: (m.nil? || m.api_status != 'success')
          }
        end

        missing_dates = metrics_array.select { |r| r[:data_unavailable] }.map { |r| r[:date] }

        # Fire-and-forget background job to fill missing/stale days
        if missing_dates.any?
          FetchYouTubeAnalyticsJob.perform_later(current_user.id)
        end

        total_views = metrics_scope.sum(:views)
        total_watch_time = metrics_scope.sum(:watch_time_hours)
        total_revenue     = metrics_scope.sum(:revenue)
        total_subscribers = metrics_scope.sum(:subscribers)

        # Previous period totals (same length immediately before current window)
        prev_start_date = start_date - days.days
        prev_end_date   = start_date - 1.day
        prev_views_scope = YoutubeDailyMetric.where(user: current_user, analytics_date: prev_start_date..prev_end_date)
        prev_total_views = prev_views_scope.sum(:views)

        # Fetch spikes for window
        spikes_records = YoutubeViewSpike.where(user: current_user, analytics_date: start_date..end_date)
        spikes = spikes_records.map { |s| { date: s.analytics_date, type: s.spike_type, message: s.message, insight: s.insight_text } }

        can_view_spikes = current_user.has_permanent_subscription? || %w[Pro Elite].include?(current_user.plan_name.to_s)

        render json: {
          success: true,
          total_views: total_views,
          metrics: metrics_array,
          spikes: spikes,
          can_view_spikes: can_view_spikes,
          prev_total_views: prev_total_views,
          total_watch_time: total_watch_time,
          total_revenue: total_revenue,
          total_subscribers: total_subscribers,
          meta: { missing_dates: missing_dates, token_expired: current_user.subscriptions.active.find_by(platform: 'youtube')&.youtube_token_expired_at.present? }
        }
      end

      # POST /api/v1/youtube_daily_metrics/refresh
      def refresh
        # Trigger background job for this user only
        begin
          FetchYouTubeAnalyticsJob.perform_later(current_user.id)
        rescue => e
          Rails.logger.error "Refresh error: #{e.message}"
        end
        render json: { success: true }
      end

      private

      def ensure_youtube_token_fresh
        YoutubeAuth.ensure_fresh_token(current_user)
      end
    end
  end
end 