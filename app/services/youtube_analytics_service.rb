require 'google/apis/youtube_v3'
require 'google/apis/youtube_analytics_v2'

class YoutubeAnalyticsService
  include Sidekiq::Worker

  BASE_URL = 'https://youtubeanalytics.googleapis.com/v2/reports'
  
  def self.fetch_live_subscriber_metrics(subscription)
    new.fetch_live_subscriber_metrics(subscription)
  end

  def fetch_live_subscriber_metrics(subscription)
    Rails.logger.info "[YouTubeAnalytics] 🔴 Fetching live subscriber metrics for subscription #{subscription.id} (#{subscription.account_name})"
    
    return unless subscription.platform == 'youtube' && subscription.active?
    
    begin
      # Refresh token if needed
      YoutubeAuth.ensure_fresh_token(subscription.user)
      
      # Get current subscriber count from Data API (more reliable for current count)
      current_count = fetch_current_subscriber_count(subscription)
      
      # Get daily gains/losses from Analytics API
      daily_metrics = fetch_daily_subscriber_changes(subscription)
      
      # Update subscription with live data
      update_subscription_metrics(subscription, current_count, daily_metrics)
      
      Rails.logger.info "[YouTubeAnalytics] ✅ Successfully updated subscriber metrics for #{subscription.account_name}"
      
    rescue Google::Apis::AuthorizationError => e
      Rails.logger.error "[YouTubeAnalytics] ❌ Authorization error for subscription #{subscription.id}: #{e.message}"
      subscription.update(token_failure_count: (subscription.token_failure_count || 0) + 1)
    rescue => e
      Rails.logger.error "[YouTubeAnalytics] ❌ Error fetching subscriber metrics for subscription #{subscription.id}: #{e.message}"
      Rails.logger.error "[YouTubeAnalytics] 🔍 Backtrace: #{e.backtrace.first(3).join('\n')}"
    end
  end

  private

  def fetch_current_subscriber_count(subscription)
    Rails.logger.info "[YouTubeAnalytics] 📊 Fetching current subscriber count from Data API"
    
    # Use Data API to get current subscriber count (most reliable)
    client = Google::Apis::YoutubeV3::YouTubeService.new
    client.authorization = subscription.google_account_token
    
    response = client.list_channels(
      'statistics',
      id: subscription.channel_id
    )
    
    if response.items.any?
      subscriber_count = response.items.first.statistics.subscriber_count.to_i
      Rails.logger.info "[YouTubeAnalytics] 📊 Current subscriber count: #{subscriber_count}"
      subscriber_count
    else
      Rails.logger.warn "[YouTubeAnalytics] ⚠️ No channel data found for channel #{subscription.channel_id}"
      subscription.current_subscriber_count || 0
    end
  end

  def fetch_daily_subscriber_changes(subscription)
    Rails.logger.info "[YouTubeAnalytics] 📈 Fetching daily subscriber changes from Analytics API"
    
    # Analytics API has 24-48h delay, so get recent data from 2-7 days ago
    start_date = 7.days.ago.strftime('%Y-%m-%d')
    end_date = 2.days.ago.strftime('%Y-%m-%d')
    
    begin
      # Use Analytics API for detailed metrics
      uri = URI(BASE_URL)
      params = {
        'ids' => "channel==#{subscription.channel_id}",
        'startDate' => start_date,
        'endDate' => end_date,
        'metrics' => 'subscribersGained,subscribersLost',
        'dimensions' => 'day'
      }
      uri.query = URI.encode_www_form(params)
      
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      
      request = Net::HTTP::Get.new(uri)
      request['Authorization'] = "Bearer #{subscription.auth_token}"
      request['Accept'] = 'application/json'
      
      response = http.request(request)
      
      if response.code == '200'
        data = JSON.parse(response.body)
        process_analytics_response(data)
      else
        Rails.logger.warn "[YouTubeAnalytics] ⚠️ Analytics API returned #{response.code}: #{response.body}"
        { gained: 0, lost: 0 }
      end
      
    rescue => e
      Rails.logger.error "[YouTubeAnalytics] ❌ Error fetching Analytics API data: #{e.message}"
      { gained: 0, lost: 0 }
    end
  end

  def process_analytics_response(data)
    Rails.logger.info "[YouTubeAnalytics] 🔍 Processing Analytics API response"
    
    gained = 0
    lost = 0
    
    if data['rows'] && data['rows'].any?
      Rails.logger.info "[YouTubeAnalytics] 📊 Found #{data['rows'].length} days of subscriber data"
      
      # Get the most recent day's changes (last row)
      most_recent_row = data['rows'].last
      if most_recent_row
        date = most_recent_row[0]
        gained = (most_recent_row[1] || 0).to_i
        lost = (most_recent_row[2] || 0).to_i
        Rails.logger.info "[YouTubeAnalytics] 📊 Most recent day (#{date}): +#{gained}/-#{lost}"
      end
      
      # Also calculate total over the period for context
      total_gained = data['rows'].sum { |row| (row[1] || 0).to_i }
      total_lost = data['rows'].sum { |row| (row[2] || 0).to_i }
      Rails.logger.info "[YouTubeAnalytics] 📈 Total over #{data['rows'].length} days: +#{total_gained}/-#{total_lost}"
    else
      Rails.logger.warn "[YouTubeAnalytics] ⚠️ No subscriber change data available"
    end
    
    Rails.logger.info "[YouTubeAnalytics] 📈 Using daily changes - Gained: #{gained}, Lost: #{lost}"
    { gained: gained, lost: lost }
  end

  def update_subscription_metrics(subscription, current_count, daily_metrics)
    Rails.logger.info "[YouTubeAnalytics] 💾 Updating subscription metrics in database"
    
    # Calculate subscriber velocity (subscribers per hour)
    velocity = calculate_subscriber_velocity(subscription, current_count)
    
    subscription.update!(
      current_subscriber_count: current_count,
      daily_subscriber_gain: daily_metrics[:gained],
      daily_subscriber_loss: daily_metrics[:lost],
      subscriber_count_updated_at: Time.current,
      hourly_subscriber_velocity: velocity,
      last_velocity_check: Time.current
    )
    
    Rails.logger.info "[YouTubeAnalytics] ✅ Updated: Count=#{current_count}, Gained=#{daily_metrics[:gained]}, Lost=#{daily_metrics[:lost]}, Velocity=#{velocity}/hr"
  end

  def calculate_subscriber_velocity(subscription, current_count)
    # Get previous subscriber count and timestamp
    previous_count = subscription.current_subscriber_count || 0
    previous_time = subscription.last_velocity_check || 15.minutes.ago
    
    # Calculate time difference in hours
    time_diff_hours = (Time.current - previous_time) / 1.hour
    
    # Avoid division by zero
    return 0.0 if time_diff_hours <= 0
    
    # Calculate subscriber change
    subscriber_change = current_count - previous_count
    
    # Calculate velocity (subscribers per hour)
    velocity = subscriber_change / time_diff_hours
    
    Rails.logger.info "[YouTubeAnalytics] 📊 Velocity calculation: #{subscriber_change} subs in #{time_diff_hours.round(2)}h = #{velocity.round(2)}/hr"
    
    velocity.round(2)
  end
end