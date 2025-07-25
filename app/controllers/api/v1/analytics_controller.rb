require 'ostruct'

module Api
  module V1
    class AnalyticsController < ApplicationController
      before_action :authenticate_user!
      
      def index
        subscription_id = params[:subscription_id]
        period = params[:period] || 'last_28'
        
        # Parse period parameter to get date range
        case period.to_s
        when 'last_7'
          days = 7
          start_date = 7.days.ago.to_date
          end_date = 1.day.ago.to_date
        when 'last_90'
          days = 90
          start_date = 90.days.ago.to_date
          end_date = 1.day.ago.to_date
        when 'last_365'
          days = 365
          start_date = 365.days.ago.to_date
          end_date = 1.day.ago.to_date
        when /\d+/
          # Handle numeric periods (legacy support)
          days = period.to_i
          start_date = days.days.ago.to_date
          end_date = 1.day.ago.to_date
        else
          # Default to last_28
          days = 28
          start_date = 28.days.ago.to_date
          end_date = 1.day.ago.to_date
        end
        
        Rails.logger.info "[Analytics API] Fetching data for period: #{period}, days: #{days}, range: #{start_date} to #{end_date}"
        
        # Get user's subscriptions
        subscriptions = current_user.subscriptions.active
        
        if subscriptions.empty?
          # No subscriptions - return empty data
          render json: {
            success: true,
            current_stats: {
              total_views: 0,
              follower_count: 0,
              revenue: 0
            },
            chart_data: {
              dates: (start_date..end_date).map { |d| d.strftime('%Y-%m-%d') },
              metrics: {
                views: Array.new(days, 0),
                followers: Array.new(days, 0),
                revenue: Array.new(days, 0)
              }
            },
            missing_dates: []
          }
          return
        end
        
        # Generate chart data from actual user data
        chart_data = generate_real_chart_data(subscriptions, start_date, end_date)
        
        # Calculate current stats
        current_stats = calculate_current_stats(subscriptions)
        
        render json: {
          success: true,
          current_stats: current_stats,
          chart_data: chart_data,
          missing_dates: []
        }
      end
      
      # NEW: KPI Summary endpoint for dashboard cards
      def kpi_summary
        period = params[:period] || 'last_28'
        platform = params[:platform]
        
        # Calculate date range (same logic as dashboard)
        case period
        when 'last_7'
          start_date = 7.days.ago.to_date
          end_date = 1.day.ago.to_date
        when 'last_90' 
          start_date = 90.days.ago.to_date
          end_date = 1.day.ago.to_date
        when 'last_365'
          start_date = 365.days.ago.to_date
          end_date = 1.day.ago.to_date
        else # last_28 or default
          start_date = 28.days.ago.to_date
          end_date = 1.day.ago.to_date
        end
        
        subscriptions = current_user.subscriptions.active
        subscriptions = subscriptions.where(platform: platform) if platform.present?
        
        # Check if user has any connected accounts
        if subscriptions.empty?
          return render json: {
            success: true,
            period: period,
            platform: platform || 'all',
            message: 'No connected accounts yet',
            kpis: {
              views: { value: 0, change: 0, status: 'no_data' },
              watch_time: { value: 0, change: 0, status: 'no_data' },
              subscribers: { value: 0, change: 0, status: 'no_data' },
              revenue: { value: 0, change: 0, status: 'no_data' }
            },
            last_updated: Time.current.iso8601
          }
        end
        
        # Calculate real KPI data
        Rails.logger.info "🔍 KPI API: Calculating data for #{subscriptions.count} subscriptions, period: #{start_date} to #{end_date}"
        kpi_data = calculate_kpi_summary(subscriptions, start_date, end_date)
        Rails.logger.info "📊 KPI API: Calculated data: #{kpi_data.inspect}"
        
        # Calculate previous period for comparison
        period_length = (end_date - start_date).days + 1
        prev_start = start_date - period_length.days
        prev_end = start_date - 1.day
        prev_kpi_data = calculate_kpi_summary(subscriptions, prev_start, prev_end)
        
        # Calculate percentage changes
        changes = {
          views: calculate_percentage_change(kpi_data[:views], prev_kpi_data[:views]),
          watch_time: calculate_percentage_change(kpi_data[:watch_time], prev_kpi_data[:watch_time]),
          subscribers: calculate_percentage_change(kpi_data[:subscribers], prev_kpi_data[:subscribers]),
          revenue: calculate_percentage_change(kpi_data[:revenue], prev_kpi_data[:revenue])
        }
        
        render json: {
          success: true,
          period: period,
          platform: platform || 'all',
          date_range: {
            start: start_date,
            end: end_date
          },
          kpis: {
            views: {
              value: kpi_data[:views],
              change: changes[:views],
              status: 'live'
            },
            watch_time: {
              value: kpi_data[:watch_time],
              change: changes[:watch_time],
              status: 'live'
            },
            subscribers: {
              value: kpi_data[:subscribers], 
              change: changes[:subscribers],
              status: 'live'
            },
            revenue: {
              value: kpi_data[:revenue],
              change: changes[:revenue],
              status: 'live'
            }
          },
          last_updated: Time.current.iso8601
        }
      end
      
      private
      
      def generate_real_chart_data(subscriptions, start_date, end_date)
        dates = (start_date..end_date).map { |d| d.strftime('%Y-%m-%d') }
        views_data = Array.new(dates.length, 0)
        followers_data = Array.new(dates.length, 0)
        revenue_data = Array.new(dates.length, 0)
        
        # Aggregate data from all subscriptions
        subscriptions.find_each do |subscription|
          # Try daily_view_trackings first (more accurate)
          trackings = subscription.daily_view_trackings
                                 .where(tracked_date: start_date..end_date)
                                 .order(:tracked_date)
          
          if trackings.any?
            trackings.each do |tracking|
              date_index = dates.index(tracking.tracked_date.strftime('%Y-%m-%d'))
              if date_index
                views_data[date_index] += tracking.daily_view_gain || 0
                followers_data[date_index] += tracking.daily_subscriber_gain || 0
                revenue_data[date_index] += tracking.estimated_revenue&.to_f || 0
              end
            end
          else
            # Fallback to daily_stats
            stats = subscription.daily_stats
                               .where(date: start_date..end_date)
                               .order(:date)
            
            # Calculate daily changes from cumulative stats
            previous_views = 0
            previous_followers = 0
            
            stats.each do |stat|
              date_index = dates.index(stat.date.strftime('%Y-%m-%d'))
              if date_index
                daily_views = (stat.views || 0) - previous_views
                daily_followers = (stat.followers || 0) - previous_followers
                
                views_data[date_index] += [daily_views, 0].max
                followers_data[date_index] += [daily_followers, 0].max
                revenue_data[date_index] += stat.revenue&.to_f || 0
                
                previous_views = stat.views || 0
                previous_followers = stat.followers || 0
              end
            end
          end
        end
        
        {
          dates: dates,
          metrics: {
            views: views_data,
            followers: followers_data,
            revenue: revenue_data
          }
        }
      end
      
      def calculate_current_stats(subscriptions)
        total_views = 0
        total_followers = 0
        total_revenue = 0
        
        subscriptions.find_each do |subscription|
          # Get latest tracking data
          latest_tracking = subscription.daily_view_trackings.recent.first
          if latest_tracking
            total_views += latest_tracking.total_views || 0
            total_followers += latest_tracking.total_subscribers || 0
            total_revenue += latest_tracking.estimated_revenue&.to_f || 0
          else
            # Fallback to latest daily stat
            latest_stat = subscription.daily_stats.recent.first
            if latest_stat
              total_views += latest_stat.views || 0
              total_followers += latest_stat.followers || 0
              total_revenue += latest_stat.revenue || 0
            end
          end
        end
        
        {
          total_views: total_views,
          follower_count: total_followers,
          revenue: total_revenue
        }
      end
      
      def calculate_kpi_summary(subscriptions, start_date, end_date)
        total_views = 0
        total_watch_time = 0
        total_subscribers = 0
        total_revenue = 0
        
        subscriptions.find_each do |subscription|
          # ALWAYS prioritize daily_view_trackings data (much richer and more accurate)
          view_trackings = subscription.daily_view_trackings
                                      .where(tracked_date: start_date..end_date)
                                      .order(:tracked_date)
          
          if view_trackings.any?
            Rails.logger.info "📊 Using daily_view_trackings: #{view_trackings.count} records"
            # Sum daily gains over the period for total metrics
            total_views += view_trackings.sum(&:daily_view_gain) || 0
            total_subscribers += view_trackings.sum(&:daily_subscriber_gain) || 0
            total_revenue += view_trackings.sum { |t| t.estimated_revenue&.to_f || 0 }
            
            # For watch time, estimate from views (YouTube avg ~4 minutes per view)
            daily_views = view_trackings.sum(&:daily_view_gain) || 0
            total_watch_time += (daily_views * 4.0 / 60.0) # Convert to hours
            
            Rails.logger.info "💰 Calculated - Views: #{total_views}, Subscribers: #{total_subscribers}, Revenue: #{total_revenue}, Watch Time: #{total_watch_time}"
          else
            Rails.logger.info "⚠️ No daily_view_trackings found, falling back to daily_stats"
            # Only fallback to daily_stats if NO tracking data exists
            daily_stats = subscription.daily_stats
                                     .where(date: start_date..end_date)
                                     .order(:date)
            
            if daily_stats.any?
              # For daily stats, we need to calculate gains between first and last
              first_stat = daily_stats.first
              last_stat = daily_stats.last
              
              total_views += (last_stat.views || 0) - (first_stat.views || 0)
              total_subscribers += (last_stat.followers || 0) - (first_stat.followers || 0)
              total_revenue += daily_stats.sum { |s| s.revenue&.to_f || 0 }
              
              # Estimate watch time from view gains
              view_gain = (last_stat.views || 0) - (first_stat.views || 0)
              total_watch_time += (view_gain * 4.0 / 60.0)
            else
              Rails.logger.info "❌ No data found in either source"
            end
          end
        end
        
        {
          views: total_views.to_i,
          watch_time: total_watch_time.round(1),
          subscribers: total_subscribers.to_i,
          revenue: total_revenue.round(2)
        }
      end
      
      def calculate_percentage_change(current, previous)
        return 0 if previous.nil? || previous.zero?
        ((current - previous).to_f / previous * 100).round(1)
      end
      
      def generate_chart_data(days)
        dates = []
        views = []
        followers = []
        likes = []
        comments = []
        shares = []
        revenue = []
        
        (days.days.ago.to_date..1.day.ago.to_date).each do |date|
          dates << date.strftime('%b %d')
          views << rand(1000..50000)
          followers << rand(100..1000)
          likes << rand(500..10000)
          comments << rand(50..1000)
          shares << rand(20..500)
          revenue << rand(10..500)
        end
        
        {
          dates: dates,
          metrics: {
            views: views,
            followers: followers,
            likes: likes,
            comments: comments,
            shares: shares,
            revenue: revenue
          }
        }
      end
    end
  end
end
