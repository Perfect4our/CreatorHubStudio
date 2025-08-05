class FetchYoutubeAnalyticsSummaryJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Fetches a 28-day summary for all users with active YouTube subscriptions.
  # This job is designed to be idempotent and safe to run multiple times.
  def perform
    User.joins(:subscriptions).where(subscriptions: { platform: 'youtube', active: true }).find_each do |user|
      with_error_handling(user) do
        fetch_summary_for_user(user)
      end
    end
  end

  private

  def fetch_summary_for_user(user)
    Rails.logger.info "Starting YouTube summary fetch for User \\##{user.id}"
    
    # Get ALL active YouTube subscriptions for multi-channel support
    subscriptions = user.subscriptions.active.where(platform: 'youtube')
    return if subscriptions.empty?

    Rails.logger.info "Found #{subscriptions.count} YouTube channels for User \\##{user.id}"

    # Ensure tokens are fresh before making API calls
    YoutubeAuth.ensure_fresh_token(user)
    
    # Define date ranges
    today = Date.current
    current_period_end = today - 1.day
    current_period_start = current_period_end - 27.days
    previous_period_end = current_period_start - 1.day
    previous_period_start = previous_period_end - 27.days

    # Aggregate data across ALL channels
    all_current_data = { views: [], subscribers: [], revenue: [] }
    all_previous_data = { views: [], subscribers: [], revenue: [] }
    
    subscriptions.each do |subscription|
      begin
        Rails.logger.info "Fetching data for channel: #{subscription.account_name} (#{subscription.channel_id})"
        service = YoutubeService.new(subscription)
        
        # Fetch data for both periods for this channel
        current_data = fetch_analytics_data(service, subscription.channel_id, current_period_start, current_period_end)
        previous_data = fetch_analytics_data(service, subscription.channel_id, previous_period_start, previous_period_end)
        
        # Aggregate the data
        all_current_data[:views] += Array(current_data[:views])
        all_current_data[:subscribers] += Array(current_data[:subscribers])
        all_current_data[:revenue] += Array(current_data[:revenue])
        
        all_previous_data[:views] += Array(previous_data[:views])
        all_previous_data[:subscribers] += Array(previous_data[:subscribers])
        all_previous_data[:revenue] += Array(previous_data[:revenue])
        
        Rails.logger.info "Successfully aggregated data for channel: #{subscription.account_name}"
      rescue => e
        Rails.logger.error "Failed to fetch data for channel #{subscription.channel_id}: #{e.message}"
        # Continue processing other channels
      end
    end

    # Build and save the aggregated summary record
    summary = build_summary(user, all_current_data, all_previous_data)
    summary.channels_count = subscriptions.count
    summary.save!
    
    Rails.logger.info "Successfully fetched and saved aggregated YouTube summary for User \\##{user.id} (#{subscriptions.count} channels)"
  end

  def fetch_analytics_data(service, channel_id, start_date, end_date)
    {
      views: service.get_views_analytics(channel_id, start_date, end_date),
      subscribers: service.get_subscriber_analytics(channel_id, start_date, end_date),
      revenue: service.get_revenue_analytics(channel_id, start_date, end_date)
    }
  end

  def build_summary(user, current_data, previous_data)
    summary = user.youtube_summaries.new(fetched_at: Time.current)

    # --- Helpers to calculate totals ---
    views_total = ->(arr) { Array(arr).sum { |r| r[:views].to_i } }
    minutes_total = ->(arr) { Array(arr).sum { |r| (r[:estimated_minutes_watched] || r[:estimatedMinutesWatched] || 0).to_i } }
    net_subs_total = ->(arr) { Array(arr).sum { |r| r[:net_subscribers].to_i } }
    revenue_total = ->(arr) { Array(arr).sum { |r| r[:estimated_revenue].to_f } }

    # Current period totals
    summary.views = views_total.call(current_data[:views])
    summary.watch_time_hours = (minutes_total.call(current_data[:views]) / 60.0)
    summary.subscribers = net_subs_total.call(current_data[:subscribers])
    summary.revenue = revenue_total.call(current_data[:revenue])

    # Previous period totals (for deltas)
    prev_views = views_total.call(previous_data[:views])
    prev_watch_time_hours = (minutes_total.call(previous_data[:views]) / 60.0)
    prev_subscribers = net_subs_total.call(previous_data[:subscribers])
    prev_revenue = revenue_total.call(previous_data[:revenue])

    # Deltas
    summary.views_delta = calculate_delta(summary.views, prev_views)
    summary.watch_time_delta = calculate_delta(summary.watch_time_hours, prev_watch_time_hours)
    summary.subscribers_delta = calculate_delta(summary.subscribers, prev_subscribers)
    summary.revenue_delta = calculate_delta(summary.revenue, prev_revenue)
    
    summary
  end

  def calculate_delta(current, previous)
    return nil if previous.nil?
    return nil if previous.zero?
    (((current.to_f - previous.to_f) / previous.to_f) * 100).round(2)
  end

  def with_error_handling(user)
    yield
  rescue => e
    Rails.logger.error "Failed to fetch YouTube summary for User \\##{user.id}: #{e.message}"
    # Optionally, notify an error tracking service like Sentry or Honeybadger
  end
end 