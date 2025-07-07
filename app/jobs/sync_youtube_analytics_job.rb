class SyncYoutubeAnalyticsJob < ApplicationJob
  queue_as :default

  MAX_API_CALLS_PER_RUN = 5000

  rescue_from(StandardError) do |exception|
    Rails.logger.error structured_log(nil, nil, nil, 'job_crash', exception.message)
    raise exception # re-raise so Sidekiq can retry if configured
  end

  # Runs hourly via Sidekiq Scheduler
  def perform
    start_time = Time.current
    api_calls = 0
    users_processed = 0

    Rails.logger.info structured_log(nil, nil, nil, 'job_start', "hourly sync started")

    Subscription.active.where(platform: 'youtube').find_each(batch_size: 100) do |sub|
      next if sub.quota_high? && sub.user.plan_name.to_s == 'Free'
      break if api_calls >= MAX_API_CALLS_PER_RUN

      users_processed += 1
      begin
        user = sub.user
        service = YoutubeDailyMetricsService.new(user)
        before_calls = service.respond_to?(:api_calls_made) ? service.api_calls_made : 0

        metrics = service.get_last_28_days
        after_calls  = service.respond_to?(:api_calls_made) ? service.api_calls_made : before_calls
        api_calls    += (after_calls - before_calls)

        missing = metrics.select { |m| m.api_status != 'success' }
        Rails.logger.info structured_log(user.id, sub.channel_id, nil, 'sync_complete', "missing=#{missing.count}")

        # Detect spikes if anything updated
        YoutubeSpikeDetectorService.new(user).detect_spikes! if missing.any?

        # Update subscription timestamp
        sub.update_column(:last_synced_at, Time.current) if sub.respond_to?(:last_synced_at)
      rescue Google::Apis::RateLimitError => e
        Rails.logger.warn structured_log(sub.user_id, sub.channel_id, nil, 'quota_exhausted', e.message)
        break # stop processing further to respect quota
      rescue Google::Apis::ClientError => e
        Rails.logger.error structured_log(sub.user_id, sub.channel_id, nil, 'client_error', e.message)
      rescue Google::Apis::ServerError, Timeout::Error, Net::OpenTimeout => e
        Rails.logger.warn structured_log(sub.user_id, sub.channel_id, nil, 'temporary_error', e.message)
        # Let Sidekiq retry default strategy
        raise e
      rescue => e
        Rails.logger.error structured_log(sub.user_id, sub.channel_id, nil, 'unknown_error', e.message)
      end
    end

    duration = (Time.current - start_time).round(2)
    Rails.logger.info structured_log(nil, nil, nil, 'job_finish', "users=#{users_processed} api_calls=#{api_calls} duration=#{duration}s")
  end

  private

  # Simple structured log (logfmt)
  def structured_log(user_id, channel_id, date, status, message)
    parts = []
    parts << "event=AnalyticsSync"
    parts << "user=#{user_id}" if user_id
    parts << "channel=#{channel_id}" if channel_id
    parts << "date=#{date}" if date
    parts << "status=#{status}"
    parts << "message=\"#{message}\""
    parts.join(' ')
  end
end 