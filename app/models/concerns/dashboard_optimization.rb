# Dashboard query optimization methods for better performance
module DashboardOptimization
  extend ActiveSupport::Concern

  module ClassMethods
    # Optimized bulk stats calculation for multiple subscriptions
    def bulk_stats_for_subscriptions(subscription_ids, start_date, end_date)
      return {} if subscription_ids.empty?
      
      # Single query to get all required data
      stats = connection.execute(
        sanitize_sql([
          <<-SQL,
            SELECT 
              s.id as subscription_id,
              s.platform,
              s.account_name,
              COALESCE(SUM(ydm.views), 0) as total_views,
              COALESCE(SUM(ydm.watch_time_minutes), 0) as total_watch_minutes,
              COALESCE(SUM(ydm.revenue), 0) as total_revenue,
              COUNT(ydm.id) as data_points
            FROM subscriptions s
            LEFT JOIN youtube_daily_metrics ydm ON s.id = ydm.subscription_id 
              AND ydm.analytics_date BETWEEN ? AND ?
            WHERE s.id IN (?)
            GROUP BY s.id, s.platform, s.account_name
          SQL
          start_date, end_date, subscription_ids
        ])
      )
      
      # Transform to hash for easy lookup
      stats.each_with_object({}) do |row, hash|
        hash[row['subscription_id'].to_i] = {
          platform: row['platform'],
          account_name: row['account_name'],
          total_views: row['total_views'].to_i,
          total_watch_hours: (row['total_watch_minutes'].to_f / 60.0).round(2),
          total_revenue: row['total_revenue'].to_f,
          data_points: row['data_points'].to_i
        }
      end
    end

    # Optimized subscriber metrics calculation
    def bulk_subscriber_metrics(subscription_ids)
      return {} if subscription_ids.empty?
      
      stats = connection.execute(
        sanitize_sql([
          <<-SQL,
            SELECT 
              id as subscription_id,
              current_subscriber_count,
              daily_subscriber_gain,
              daily_subscriber_loss,
              hourly_subscriber_velocity,
              subscriber_count_updated_at
            FROM subscriptions 
            WHERE id IN (?) AND platform = 'youtube'
          SQL
          subscription_ids
        ])
      )
      
      stats.each_with_object({}) do |row, hash|
        hash[row['subscription_id'].to_i] = {
          current_count: row['current_subscriber_count'].to_i,
          daily_gain: row['daily_subscriber_gain'].to_i,
          daily_loss: row['daily_subscriber_loss'].to_i,
          hourly_velocity: row['hourly_subscriber_velocity'].to_f,
          updated_at: row['subscriber_count_updated_at']
        }
      end
    end

    # Optimized chart data calculation for dashboard
    def bulk_chart_data_for_subscriptions(subscription_ids, start_date, end_date)
      return {} if subscription_ids.empty?
      
      # Single query to get all chart data points
      chart_data = connection.execute(
        sanitize_sql([
          <<-SQL,
            SELECT 
              ydm.subscription_id,
              ydm.analytics_date,
              COALESCE(ydm.views, 0) as views,
              COALESCE(ydm.watch_time_minutes, 0) as watch_time_minutes,
              COALESCE(ydm.subscribers, 0) as subscribers,
              COALESCE(ydm.revenue, 0) as revenue
            FROM youtube_daily_metrics ydm
            WHERE ydm.subscription_id IN (?)
              AND ydm.analytics_date BETWEEN ? AND ?
            ORDER BY ydm.subscription_id, ydm.analytics_date
          SQL
          subscription_ids, start_date, end_date
        ])
      )
      
      # Group by subscription_id for easy access
      chart_data.group_by { |row| row['subscription_id'].to_i }
                .transform_values do |rows|
                  {
                    dates: rows.map { |r| r['analytics_date'] },
                    views: rows.map { |r| r['views'].to_i },
                    watch_minutes: rows.map { |r| r['watch_time_minutes'].to_i },
                    subscribers: rows.map { |r| r['subscribers'].to_i },
                    revenue: rows.map { |r| r['revenue'].to_f }
                  }
                end
    end
  end

  # Instance methods for individual subscription optimization
  def cached_stats_for_period(start_date, end_date)
    Rails.cache.fetch(
      "subscription_stats_#{id}_#{start_date}_#{end_date}",
      expires_in: 15.minutes,
      race_condition_ttl: 30.seconds
    ) do
      calculate_stats_for_period(start_date, end_date)
    end
  end

  private

  def calculate_stats_for_period(start_date, end_date)
    if platform == 'youtube'
      metrics = youtube_daily_metrics
                .where(analytics_date: start_date..end_date)
                .pluck(:views, :watch_time_minutes, :revenue, :subscribers)
      
      {
        total_views: metrics.sum { |m| m[0] || 0 },
        total_watch_hours: (metrics.sum { |m| m[1] || 0 } / 60.0).round(2),
        total_revenue: metrics.sum { |m| m[2] || 0 },
        subscriber_data: metrics.map { |m| m[3] || 0 }
      }
    else
      # TikTok or other platforms
      stats = daily_stats.where(date: start_date..end_date)
                         .pluck(:views, :followers, :revenue)
      
      {
        total_views: stats.sum { |s| s[0] || 0 },
        total_followers: stats.map { |s| s[1] || 0 }.max || 0,
        total_revenue: stats.sum { |s| s[2] || 0 }
      }
    end
  end
end
