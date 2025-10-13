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
        when 'last_28'
          days = 28
          start_date = 28.days.ago.to_date
          end_date = 1.day.ago.to_date
        when 'last_90'
          days = 90
          start_date = 90.days.ago.to_date
          end_date = 1.day.ago.to_date
        when 'last_365'
          days = 365
          start_date = 365.days.ago.to_date
          end_date = 1.day.ago.to_date
        when /^\d+$/
          # Handle pure numeric periods (legacy support)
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
        
        # Convert chart_data to frontend format if it's not already
        frontend_chart_data = []
        
        if chart_data.is_a?(Array)
          # New format - already has estimated flags
          frontend_chart_data = chart_data
        elsif chart_data && chart_data[:dates] && chart_data[:metrics]
          # Old format - convert to new format
          chart_data[:dates].each_with_index do |date, index|
            views_value = chart_data[:metrics][:views][index] || 0
            views_value = views_value.is_a?(Numeric) ? views_value.to_i : 0
            
            frontend_chart_data << {
              "date" => date,
              "views" => views_value,
              "estimated" => false  # Old format doesn't have estimates
            }
          end
        end

        # Ensure consistent response format
        render json: {
          success: true,
          current_stats: current_stats,
          chart_data: frontend_chart_data,
          metrics: frontend_chart_data,  # Also provide as 'metrics' for compatibility
          missing_dates: []
        }
      end
      
      # NEW: KPI Summary endpoint for dashboard cards with versioned caching
      def kpi_summary
        period = params[:period] || 'last_28'
        platform = params[:platform]

        # Get filtered subscriptions
        subscriptions = current_user.subscriptions.active
        subscriptions = subscriptions.where(platform: platform) if platform.present?

        # Check if user has any connected accounts
        if subscriptions.empty?
          return render json: {
            success: true,
            loading: false,
            ready: true,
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

        # Use unified AnalyticsCache
        subscription_ids = subscriptions.pluck(:id)
        scope_params = { 
          subscription_ids: subscription_ids, 
          period: period, 
          platform: platform || 'all' 
        }

        Rails.logger.info "[KPI::API] 🔍 Using unified cache for subs: #{subscription_ids}, period: #{period}"

        result = AnalyticsCache.fetch(:kpi, current_user.id, scope_params) do
          compute_kpi_summary_with_cache(subscriptions, period, platform)
        end

        render json: result
      end
      
      # Compute KPI summary data with ready check for caching
      def compute_kpi_summary_with_cache(subscriptions, period, platform)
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

        subscription_ids = subscriptions.pluck(:id)

        # Check loading state - bypass cache for brand new subscriptions
        has_data = subscriptions.any? { |s| s.youtube_daily_metrics.where('analytics_date >= ?', start_date).exists? }
        jobs_running = current_user.youtube_jobs_running?
        any_subscription_needs_jobs = subscriptions.any?(&:needs_initial_jobs?)

        # For brand-new subscriptions (<5min or until has_data_for(range)), bypass cache
        is_brand_new = subscriptions.any? { |s| s.created_at > 5.minutes.ago || !has_data }

        if is_brand_new || (!has_data && (jobs_running || any_subscription_needs_jobs))
          Rails.logger.info "[KPI::API] 🚫 Brand new subscription or still syncing - not ready for cache"
          ReadyCache.not_ready!("Data still syncing for new subscriptions")
        end

        # Calculate real KPI data
        Rails.logger.info "[KPI::API] 🔍 Calculating data for #{subscriptions.count} subscriptions, period: #{start_date} to #{end_date}"
        kpi_data = calculate_kpi_summary(subscriptions, start_date, end_date)
        Rails.logger.info "[KPI::API] 📊 Calculated data: #{kpi_data.inspect}"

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

        # Check if data is ready (has signal)
        has_signal = kpi_data[:views] > 0 || kpi_data[:subscribers].abs > 0 || kpi_data[:revenue] > 0
        ready = has_signal

        Rails.logger.info "[KPI::API] 📊 Ready check - has_signal: #{has_signal}, ready: #{ready}"

        {
          success: true,
          loading: false,
          ready: ready,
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

      # Export analytics data as CSV
      def export_csv
        period = params[:period] || 'last_28'
        platform = params[:platform]

        # Get date range (same logic as kpi_summary)
        start_date, end_date = get_date_range(period)

        # Get subscriptions
        subscriptions = current_user.subscriptions.active
        subscriptions = subscriptions.where(platform: platform) if platform.present?

        # Generate CSV data
        csv_data = generate_csv_data(subscriptions, start_date, end_date, period)

        send_data csv_data,
                  filename: "dashboard-analytics-#{Date.current.strftime('%Y-%m-%d')}.csv",
                  type: 'text/csv',
                  disposition: 'attachment'
      end
      
      # Export analytics data as PDF
      def export_pdf
        begin
          period = params[:period] || 'last_28'
          platform = params[:platform]
          
          # Get date range (same logic as kpi_summary)
          start_date, end_date = get_date_range(period)
          
          # Get subscriptions
          subscriptions = current_user.subscriptions.active
          subscriptions = subscriptions.where(platform: platform) if platform.present?
          
          # Get data for PDF
          kpi_data = calculate_kpi_summary(subscriptions, start_date, end_date)
          chart_data = generate_real_chart_data(subscriptions, start_date, end_date)
          
          Rails.logger.info "[PDF Export] Generating PDF for user #{current_user.id}, period: #{period}, platform: #{platform}"
          
          # Render HTML first to check for errors
          html_content = render_to_string(
            template: 'shared/analytics_report.pdf',
            layout: 'pdf',
            locals: {
              user: current_user,
              period: period,
              platform: platform,
              date_range: { start: start_date, end: end_date },
              kpi_data: kpi_data,
              chart_data: chart_data,
              subscriptions: subscriptions
            }
          )
          
          Rails.logger.info "[PDF Export] HTML rendered successfully, generating PDF..."
          
          # Render PDF with error handling
          pdf = WickedPdf.new.pdf_from_string(
            html_content,
            page_size: 'A4',
            margin: { top: 20, bottom: 20, left: 20, right: 20 },
            disable_smart_shrinking: true,
            enable_local_file_access: true,
            print_media_type: true
          )
          
          Rails.logger.info "[PDF Export] PDF generated successfully, size: #{pdf.bytesize} bytes"
          
          send_data pdf,
                    filename: "dashboard-report-#{Date.current.strftime('%Y-%m-%d')}.pdf",
                    type: 'application/pdf',
                    disposition: 'attachment'
                    
        rescue => e
          Rails.logger.error "[PDF Export] Error generating PDF: #{e.message}"
          Rails.logger.error "[PDF Export] Backtrace: #{e.backtrace.first(10).join('\n')}"
          
          render json: {
            success: false,
            error: "Failed to generate PDF report: #{e.message}"
          }, status: :internal_server_error
        end
      end
      
      # Refresh analytics data by triggering background jobs
      def refresh
        begin
          subscriptions = current_user.subscriptions.active
          
          if subscriptions.empty?
            return render json: { 
              success: false, 
              message: 'No connected accounts to refresh' 
            }
          end
          
          # Track refresh initiated
          Rails.logger.info "[Analytics Refresh] User #{current_user.id} initiated manual refresh for #{subscriptions.count} subscriptions"
          
          refresh_count = 0
          
          # Trigger refresh for each platform
          subscriptions.group_by(&:platform).each do |platform, platform_subs|
            case platform
            when 'youtube'
              platform_subs.each do |subscription|
                # Enqueue YouTube analytics job for this subscription
                FetchYoutubeAnalyticsJob.perform_async(subscription.id)
                refresh_count += 1
                Rails.logger.info "[Analytics Refresh] Enqueued YouTube job for subscription #{subscription.id}"
              end
            when 'tiktok'
              platform_subs.each do |subscription|
                # Enqueue TikTok job for this subscription
                FetchTikTokDataJob.perform_async(subscription.id) if defined?(FetchTikTokDataJob)
                refresh_count += 1
                Rails.logger.info "[Analytics Refresh] Enqueued TikTok job for subscription #{subscription.id}"
              end
            else
              Rails.logger.warn "[Analytics Refresh] Unknown platform: #{platform}"
            end
          end
          
          if refresh_count > 0
            render json: {
              success: true,
              message: "Analytics refresh started for #{refresh_count} account(s). Data will update in 1-2 minutes.",
              jobs_enqueued: refresh_count
            }
          else
            render json: {
              success: false,
              message: "No supported platforms found to refresh"
            }
          end
          
        rescue => e
          Rails.logger.error "[Analytics Refresh] Error: #{e.message}"
          render json: {
            success: false,
            message: "Failed to start refresh: #{e.message}"
          }, status: :internal_server_error
        end
      end
      
      private
      
      def generate_real_chart_data(subscriptions, start_date, end_date)
        Rails.logger.info "[Analytics API] 🔍 Generating chart data for #{subscriptions.count} subscriptions from #{start_date} to #{end_date}"
        
        # ENHANCED: Use the same service as dashboard to include estimated views
        all_chart_points = []
        
        subscriptions.find_each do |subscription|
          Rails.logger.info "[Analytics API] 📊 Processing subscription #{subscription.id} (#{subscription.display_name})"
          
          if subscription.platform == 'youtube'
            begin
              # Use the SAME method as the dashboard to get data WITH estimates
              chart_data_with_estimates = YoutubeDailyMetricsService.get_last_28_days_with_estimates_for_subscription(subscription)
              
              Rails.logger.info "[Analytics API] ✅ Got #{chart_data_with_estimates.length} data points (with estimates)"
              
              # Convert to the format expected by the frontend (same as PagesController)
              subscription_points = chart_data_with_estimates.map do |point|
                {
                  date: point[:date].strftime("%Y-%m-%d"),
                  views: point[:views].to_i,
                  estimated: point[:estimated] || false,
                  subscription_id: subscription.id
                }
              end
              
              all_chart_points.concat(subscription_points)
              
            rescue => e
              Rails.logger.error "[Analytics API] ❌ Error getting estimates for subscription #{subscription.id}: #{e.message}"
              
              # Fallback to basic youtube_daily_metrics without estimates
              youtube_metrics = subscription.youtube_daily_metrics
                                          .where(analytics_date: start_date..end_date)
                                          .order(:analytics_date)
              
              if youtube_metrics.any?
                Rails.logger.info "[Analytics API] 📊 Fallback: Using basic youtube_daily_metrics: #{youtube_metrics.count} records"
                
                fallback_points = youtube_metrics.map do |metric|
                  {
                    date: metric.analytics_date.strftime('%Y-%m-%d'),
                    views: metric.views || 0,
                    estimated: false,
                    subscription_id: subscription.id
                  }
                end
                
                all_chart_points.concat(fallback_points)
              end
            end
          end
        end
        
        # Aggregate by date (combine multiple subscriptions)
        dates = (start_date..end_date).map { |d| d.strftime('%Y-%m-%d') }
        aggregated_data = {}
        
        dates.each do |date|
          points_for_date = all_chart_points.select { |p| p[:date] == date }
          
          total_views = points_for_date.sum { |p| p[:views] }
          has_estimates = points_for_date.any? { |p| p[:estimated] }
          
          aggregated_data[date] = {
            views: total_views,
            estimated: has_estimates
          }
        end
        
        # Build final response format
        views_data = dates.map { |date| aggregated_data[date][:views] }
        estimated_flags = dates.map { |date| aggregated_data[date][:estimated] }
        
        total_views = views_data.sum
        estimated_count = estimated_flags.count(true)
        
        Rails.logger.info "[Analytics API] 📊 Chart data generated: #{total_views} total views across #{dates.length} days"
        Rails.logger.info "[Analytics API] 📊 Estimated data points: #{estimated_count}/#{dates.length}"
        Rails.logger.info "[Analytics API] 📊 Sample data: #{views_data.first(5)}"
        
        # Return the chart points in the format expected by the frontend
        chart_data = dates.map.with_index do |date, index|
          {
            "date" => date,
            "views" => views_data[index],
            "estimated" => estimated_flags[index]
          }
        end
        
        chart_data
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
        Rails.logger.info "[KPI::API] 📊 Calculating KPI summary for #{subscriptions.count} subscriptions"
        Rails.logger.info "[KPI::API] 📊 Date range: #{start_date} to #{end_date}"

        # Use the SAME data source and logic as the chart data for consistency
        subscription_ids = subscriptions.pluck(:id)

        if subscription_ids.any?
          total_views = 0
          total_watch_time = 0
          total_subscribers = 0
          total_revenue = 0

          subscriptions.find_each do |subscription|
            Rails.logger.info "[KPI::API] 📊 Processing subscription #{subscription.id} (#{subscription.platform})"

            if subscription.platform == 'youtube'
              # Use the SAME service as the chart data for YouTube
              begin
                chart_data = YoutubeDailyMetricsService.get_last_28_days_with_estimates_for_subscription(subscription)
                Rails.logger.info "[KPI::API] 📊 Got #{chart_data.length} data points from service"

                # Filter to our date range and calculate totals
                period_data = chart_data.select do |point|
                  date = point[:date].to_date
                  date >= start_date && date <= end_date
                end

                if period_data.any?
                  period_views = period_data.sum { |p| p[:views] || 0 }
                  period_revenue = period_data.sum { |p| p[:revenue] || 0 }

                  # Get subscriber change (last - first)
                  sorted_data = period_data.sort_by { |p| p[:date] }
                  first_subs = sorted_data.first[:subscribers] || 0
                  last_subs = sorted_data.last[:subscribers] || 0
                  period_subs = last_subs - first_subs

                  total_views += period_views
                  total_subscribers += period_subs
                  total_revenue += period_revenue

                  # Estimate watch time from views (YouTube avg ~4 minutes per view)
                  total_watch_time += (period_views * 4.0 / 60.0)

                  Rails.logger.info "[KPI::API] 📊   YouTube #{subscription.id}: #{period_views} views, #{period_subs} subs, $#{period_revenue.round(2)} revenue"
                end

              rescue => e
                Rails.logger.error "[KPI::API] ❌ Error getting YouTube data for subscription #{subscription.id}: #{e.message}"

                # Fallback to direct youtube_daily_metrics query
                Rails.logger.info "[KPI::API] 📊 Fallback to direct youtube_daily_metrics query"
                youtube_metrics = subscription.youtube_daily_metrics
                                              .where(analytics_date: start_date..end_date)
                                              .order(:analytics_date)

                if youtube_metrics.any?
                  period_views = youtube_metrics.sum(:views) || 0
                  period_revenue = youtube_metrics.sum(:revenue) || 0

                  # Calculate subscriber change
                  first_metric = youtube_metrics.first
                  last_metric = youtube_metrics.last
                  period_subs = (last_metric.subscribers || 0) - (first_metric.subscribers || 0)

                  total_views += period_views
                  total_subscribers += period_subs
                  total_revenue += period_revenue
                  total_watch_time += (period_views * 4.0 / 60.0)

                  Rails.logger.info "[KPI::API] 📊   YouTube #{subscription.id} (fallback): #{period_views} views, #{period_subs} subs, $#{period_revenue.round(2)} revenue"
                end
              end
            else
              # For non-YouTube platforms, try the original logic
              view_trackings = subscription.daily_view_trackings
                                          .where(tracked_date: start_date..end_date)
                                          .order(:tracked_date)

              if view_trackings.any?
                Rails.logger.info "[KPI::API] 📊 Using daily_view_trackings for subscription #{subscription.id}: #{view_trackings.count} records"

                period_views = view_trackings.sum(&:daily_view_gain) || 0
                period_subs = view_trackings.sum(&:daily_subscriber_gain) || 0
                period_revenue = view_trackings.sum { |t| t.estimated_revenue&.to_f || 0 }

                total_views += period_views
                total_subscribers += period_subs
                total_revenue += period_revenue
                total_watch_time += (period_views * 4.0 / 60.0)

                Rails.logger.info "[KPI::API] 📊   #{subscription.platform.capitalize} #{subscription.id}: +#{period_views} views, +#{period_subs} subs, +$#{period_revenue.round(2)} revenue"
              else
                # Fallback to daily_stats
                Rails.logger.info "[KPI::API] 📊 Fallback to daily_stats for subscription #{subscription.id}"
                daily_stats = subscription.daily_stats
                                           .where(date: start_date..end_date)
                                           .order(:date)

                if daily_stats.any?
                  first_stat = daily_stats.first
                  last_stat = daily_stats.last

                  period_views = (last_stat.views || 0) - (first_stat.views || 0)
                  period_subs = (last_stat.followers || 0) - (first_stat.followers || 0)
                  period_revenue = daily_stats.sum { |s| s.revenue&.to_f || 0 }

                  total_views += [period_views, 0].max
                  total_subscribers += period_subs
                  total_revenue += period_revenue
                  total_watch_time += ([period_views, 0].max * 4.0 / 60.0)

                  Rails.logger.info "[KPI::API] 📊   #{subscription.platform.capitalize} #{subscription.id} (fallback): +#{period_views} views, +#{period_subs} subs, +$#{period_revenue.round(2)} revenue"
                end
              end
            end
          end
        else
          total_views = total_watch_time = total_subscribers = total_revenue = 0
        end

        result = {
          views: total_views.to_i,
          watch_time: total_watch_time.round(1),
          subscribers: total_subscribers.to_i,
          revenue: total_revenue.round(2)
        }

        Rails.logger.info "[KPI::API] 📊 Final KPI summary: #{result}"
        result
      end
      
      def calculate_percentage_change(current, previous)
        return 0 if previous.nil? || previous.zero?
        ((current - previous).to_f / previous * 100).round(1)
      end
      
      def get_date_range(period)
        case period
        when 'last_7'
          [7.days.ago.to_date, 1.day.ago.to_date]
        when 'last_90' 
          [90.days.ago.to_date, 1.day.ago.to_date]
        when 'last_365'
          [365.days.ago.to_date, 1.day.ago.to_date]
        else # last_28 or default
          [28.days.ago.to_date, 1.day.ago.to_date]
        end
      end
      
      def generate_csv_data(subscriptions, start_date, end_date, period)
        require 'csv'
        
        CSV.generate(headers: true) do |csv|
          # Add header row
          csv << [
            'Date',
            'Platform', 
            'Account Name',
            'Daily Views',
            'Daily Subscribers',
            'Total Views',
            'Total Subscribers',
            'Estimated Revenue'
          ]
          
          # Add summary row with totals
          kpi_data = calculate_kpi_summary(subscriptions, start_date, end_date)
          csv << [
            "SUMMARY (#{period})",
            'All Platforms',
            "#{subscriptions.count} connected account(s)",
            kpi_data[:views],
            kpi_data[:subscribers],
            '',
            '',
            "$#{kpi_data[:revenue]}"
          ]
          
          # Add blank row
          csv << []
          
          # Add daily data for each subscription
          subscriptions.each do |subscription|
            # Get daily tracking data
            trackings = subscription.daily_view_trackings
                                   .where(tracked_date: start_date..end_date)
                                   .order(:tracked_date)
            
            if trackings.any?
              trackings.each do |tracking|
                csv << [
                  tracking.tracked_date.strftime('%Y-%m-%d'),
                  subscription.platform&.capitalize,
                  subscription.account_name || subscription.platform_user_id,
                  tracking.daily_view_gain || 0,
                  tracking.daily_subscriber_gain || 0,
                  tracking.total_views || 0,
                  tracking.total_subscribers || 0,
                  tracking.estimated_revenue ? "$#{tracking.estimated_revenue.round(2)}" : '$0.00'
                ]
              end
            else
              # Fallback to daily stats if no tracking data
              daily_stats = subscription.daily_stats
                                       .where(date: start_date..end_date)
                                       .order(:date)
              
              previous_views = 0
              previous_subs = 0
              
              daily_stats.each do |stat|
                daily_views = (stat.views || 0) - previous_views
                daily_subs = (stat.followers || 0) - previous_subs
                
                csv << [
                  stat.date.strftime('%Y-%m-%d'),
                  subscription.platform&.capitalize,
                  subscription.account_name || subscription.platform_user_id,
                  [daily_views, 0].max,
                  daily_subs,
                  stat.views || 0,
                  stat.followers || 0,
                  stat.revenue ? "$#{stat.revenue.round(2)}" : '$0.00'
                ]
                
                previous_views = stat.views || 0
                previous_subs = stat.followers || 0
              end
            end
            
            # Add blank row between accounts
            csv << []
          end
          
          # Add footer with export info
          csv << []
          csv << ['Export Info', '', '', '', '', '', '', '']
          csv << ['Generated by', 'CreatorHub Studio', '', '', '', '', '', '']
          csv << ['Export Date', Date.current.strftime('%Y-%m-%d'), '', '', '', '', '', '']
          csv << ['User Email', current_user.email, '', '', '', '', '', '']
          csv << ['Period', period, '', '', '', '', '', '']
          csv << ['Date Range', "#{start_date} to #{end_date}", '', '', '', '', '', '']
        end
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
