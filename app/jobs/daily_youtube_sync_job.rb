class DailyYoutubeSyncJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Runs nightly (configured via config/recurring.yml)
  # For each active YouTube subscription, ensure the last 28-day metrics window is populated.
  # Can also be called for a specific user with user_id parameter
  def perform(user_id = nil)
    if user_id
      Rails.logger.info "🔄 Running DailyYoutubeSyncJob for user ##{user_id}..."
      process_user(user_id)
    else
      Rails.logger.info "🔄 Running DailyYoutubeSyncJob for all users..."
      process_all_users
    end
  end

  private

  def process_user(user_id)
    user = User.find_by(id: user_id)
    unless user
      Rails.logger.warn "DailyYoutubeSyncJob: User ##{user_id} not found"
      return
    end

    subscription = user.subscriptions.active.find_by(platform: 'youtube')
    unless subscription
      Rails.logger.warn "DailyYoutubeSyncJob: User ##{user_id} has no active YouTube subscription"
      return
    end

    begin
      # Process each YouTube subscription separately
      subscriptions = user.subscriptions.active.where(platform: 'youtube')
      total_metrics = 0
      total_missing = 0
      
      subscriptions.each do |subscription|
        Rails.logger.info "DailyYoutubeSyncJob: Processing subscription ##{subscription.id} (#{subscription.account_name})"
        service = YoutubeDailyMetricsService.new(user, subscription)
        metrics = service.get_last_28_days

        missing = metrics.select { |m| m.api_status != 'success' }
        total_metrics += metrics.count
        total_missing += missing.count
        
        Rails.logger.info "Subscription ##{subscription.id}: synced #{metrics.count} days (missing: #{missing.count})"
      end
      
      Rails.logger.info "User ##{user_id}: synced #{total_metrics} total days across #{subscriptions.count} channels (missing: #{total_missing})"
    rescue => e
      Rails.logger.error "DailyYoutubeSyncJob error for user ##{user_id}: #{e.message}"
      YoutubeApiLog.create!(
        user: user,
        operation: 'daily_sync_job',
        analytics_date: nil,
        error_message: e.message,
        metadata: { user_id: user_id }
      ) rescue nil
    end
  end

  def process_all_users
    subscriptions = Subscription.where(platform: 'youtube', active: true)
    Rails.logger.info "Processing #{subscriptions.count} YouTube subscriptions"

    subscriptions.find_each do |sub|
      begin
        user = sub.user
        service = YoutubeDailyMetricsService.new(user)
        metrics = service.get_last_28_days

        missing = metrics.select { |m| m.api_status != 'success' }
        Rails.logger.info "Subscription ##{sub.id}: synced #{metrics.count} days (missing: #{missing.count})"
      rescue => e
        Rails.logger.error "DailyYoutubeSyncJob error for subscription ##{sub.id}: #{e.message}"
        YoutubeApiLog.create!(
          user: sub.user,
          operation: 'daily_sync_job',
          analytics_date: nil,
          error_message: e.message,
          metadata: { subscription_id: sub.id }
        ) rescue nil
      end
    end

    Rails.logger.info "✅ DailyYoutubeSyncJob completed"
  end
end 