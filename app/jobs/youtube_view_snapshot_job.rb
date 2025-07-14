class YoutubeViewSnapshotJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  def perform(user_id)
    user = User.find(user_id)
    subscription = user.subscriptions.active.find_by(platform: 'youtube')
    
    return unless subscription
    
    Rails.logger.info "[YouTubeSnapshot] 🔄 Fetching snapshots for user ##{user_id}"
    
    # Fetch today's and yesterday's snapshots
    today = Date.current
    yesterday = today - 1.day
    
    service = YoutubeService.new(subscription)
    
    [today, yesterday].each do |date|
      begin
        # Get public stats for this date
        stats = service.get_public_stats rescue nil
        next unless stats && stats[:total_views]
        
        # Create or update snapshot
        snapshot = YoutubeViewSnapshot.find_or_initialize_by(
          user_id: user_id,
          snapshot_date: date
        )
        
        snapshot.update!(
          total_views: stats[:total_views],
          source: 'data_api'
        )
        
        Rails.logger.info "[YouTubeSnapshot] ✅ Updated snapshot for #{date}: #{stats[:total_views]} views"
      rescue => e
        Rails.logger.error "[YouTubeSnapshot] ❌ Failed to fetch snapshot for #{date}: #{e.message}"
      end
    end
  end
end 