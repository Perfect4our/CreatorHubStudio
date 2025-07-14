class CreateDailyAnalyticsSnapshotsJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  def perform
    # Process all active subscriptions
    Subscription.find_each do |subscription|
      # Skip if we already have a snapshot for today
      next if subscription.analytics_snapshots.exists?(snapshot_date: Date.current)
      
      # Only create TikTok jobs for TikTok subscriptions
      if subscription.platform == 'tiktok'
        FetchTikTokDataJob.perform_async(subscription.id)
      end
    end
    
    # Schedule next run for tomorrow
    CreateDailyAnalyticsSnapshotsJob.perform_in(1.day)
  end
end
