class RefreshViewsBatchJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  BATCH_SIZE = 5
  JITTER_SEC = 2

  def perform
    subs = Subscription.active.where(platform: 'youtube').order('last_analytics_sync NULLS FIRST')
    subs.find_in_batches(batch_size: BATCH_SIZE).with_index do |batch, idx|
      batch.each do |sub|
        FetchYoutubeAnalyticsJob.perform_in(idx * JITTER_SEC, sub.user_id)
      end
    end
  end
end 