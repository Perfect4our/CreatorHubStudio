# app/jobs/fetch_youtube_data_job.rb
class FetchYoutubeDataJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 3

  MAX_DAYS = 28

  def perform(subscription_id)
    start_time = Time.current
    Rails.logger.info "[YouTube::DataJob] 🚀 Starting data fetch for subscription #{subscription_id}"
    
    # Find and validate subscription
    subscription = Subscription.find_by(id: subscription_id)
    unless subscription
      Rails.logger.info "[YouTube::DataJob] ⏭️ Subscription #{subscription_id} not found (likely deleted/reconnected) - skipping job"
      return
    end
    
    unless subscription.platform == 'youtube'
      Rails.logger.error "[YouTube::DataJob] ❌ Subscription #{subscription_id} is not YouTube platform (#{subscription.platform})"
      return
    end
    
    unless subscription.active?
      Rails.logger.info "[YouTube::DataJob] ⏸️ Subscription #{subscription_id} is inactive - skipping"
      return
    end
    
    # Check for demo mode
    if ENV['DEMO_MODE'] == 'true'
      Rails.logger.info "[YouTube::DataJob] 🏃 Demo mode enabled - skipping real data fetch"
      return
    end

    youtube_service = YoutubeService.new(subscription)
    
    # Proactively refresh token if needed
    unless youtube_service.refresh_access_token_if_needed
      Rails.logger.error "[YouTube::DataJob] ❌ Token refresh failed for subscription #{subscription_id} - marking as inactive"
      subscription.update_columns(active: false, deactivated_at: Time.current)
      return
    end

    Rails.logger.info "[YouTube::DataJob] 📊 Token validated - proceeding with data fetch"

    # Fetch last 28 days of daily metrics from Analytics API
    end_date = Date.yesterday # YouTube API has 1-2 day delay
    start_date = end_date - (MAX_DAYS - 1).days
    
    # Check which dates we still need to fetch
    existing_dates = YoutubeDailyMetric
                       .where(subscription_id: subscription.id, user_id: subscription.user_id)
                       .where(analytics_date: start_date..end_date)
                       .where(api_status: 'success')
                       .pluck(:analytics_date)

    wanted_dates = (start_date..end_date).to_a
    missing_dates = wanted_dates - existing_dates

    Rails.logger.info "[YouTube::DataJob] 📅 Found #{missing_dates.size} missing days out of #{wanted_dates.size} total days (#{start_date} to #{end_date})"

    return if missing_dates.empty?

    # Fetch each missing day and safely upsert to youtube_daily_metrics
    success_count = 0
    error_count = 0

    missing_dates.each_with_index do |date, index|
      iso_date = date.iso8601
      Rails.logger.debug "[YouTube::DataJob] 📈 Fetching data for #{iso_date} (#{index + 1}/#{missing_dates.size})"
      
      begin
        # Fetch data from YouTube Analytics API
        analytics_data = youtube_service.fetch_daily_analytics(iso_date)
        
        if analytics_data
          # Use safe upsert to prevent PG::UniqueViolation
          YoutubeDailyMetric.safe_upsert({
            user_id: subscription.user_id,
            subscription_id: subscription.id,
            analytics_date: date,
            views: analytics_data[:views] || 0,
            watch_time_hours: analytics_data[:watch_time_hours] || 0,
            watch_time_minutes: analytics_data[:watch_time_minutes] || 0,
            subscribers: analytics_data[:subs] || 0,
            revenue: analytics_data[:revenue] || 0,
            api_status: 'success',
            error_message: nil,
            created_at: Time.current,
            updated_at: Time.current
          })
          success_count += 1
          Rails.logger.debug "[YouTube::DataJob] ✅ Successfully stored data for #{iso_date}: #{analytics_data[:views]} views, #{analytics_data[:subs]} subs, $#{analytics_data[:revenue]} revenue"
        else
          # Mark as missing if no data returned
          YoutubeDailyMetric.safe_upsert({
            user_id: subscription.user_id,
            subscription_id: subscription.id,
            analytics_date: date,
            views: 0,
            watch_time_hours: 0,
            subscribers: 0,
            revenue: 0,
            api_status: 'missing',
            error_message: 'No data available from YouTube API',
            created_at: Time.current,
            updated_at: Time.current
          })
          Rails.logger.warn "[YouTube::DataJob] ⚠️ No data returned for #{iso_date}"
        end
        
      rescue => e
        error_count += 1
        Rails.logger.warn "[YouTube::DataJob] ⚠️ Failed to fetch/store data for #{iso_date}: #{e.message}"
        
        # Mark as errored with retry capability
        begin
          YoutubeDailyMetric.safe_upsert({
            user_id: subscription.user_id,
            subscription_id: subscription.id,
            analytics_date: date,
            views: 0,
            watch_time_hours: 0,
            subscribers: 0,
            revenue: 0,
            api_status: 'errored',
            error_message: e.message.truncate(255),
            created_at: Time.current,
            updated_at: Time.current
          })
        rescue => upsert_error
          Rails.logger.error "[YouTube::DataJob] ❌ Failed to save error record for #{iso_date}: #{upsert_error.message}"
        end
      end
    end

    # Update last sync timestamp
    subscription.update_column(:last_synced_at, Time.current) if subscription.respond_to?(:last_synced_at)

    duration = Time.current - start_time
    Rails.logger.info "[YouTube::DataJob] ✅ Completed data fetch for subscription #{subscription_id} in #{duration.round(2)}s"
    Rails.logger.info "[YouTube::DataJob] 📊 Results: #{success_count} successful, #{error_count} errors out of #{missing_dates.size} dates"

  rescue => e
    duration = Time.current - start_time
    Rails.logger.error "[YouTube::DataJob] ❌ Fatal error after #{duration.round(2)}s for subscription #{subscription_id}: #{e.class.name} - #{e.message}"
    Rails.logger.error "[YouTube::DataJob] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    # Handle specific error types
    case e
    when ActiveRecord::RecordNotFound
      Rails.logger.error "[YouTube::DataJob] Subscription or related record was deleted - not retrying"
      return
    when Net::TimeoutError, Net::ReadTimeoutError, Errno::ECONNRESET
      Rails.logger.warn "[YouTube::DataJob] Network error - will retry with exponential backoff"
    else
      Rails.logger.warn "[YouTube::DataJob] Unknown error - will retry with exponential backoff"
    end
    
    # Re-raise to trigger Sidekiq retry
    raise e
  end
end