class YoutubeViewSnapshotJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 2

  # Create daily YouTube view snapshots for users
  # Can be called for a specific user or all users
  def perform(user_id = nil)
    if user_id
      process_single_user(user_id)
    else
      process_all_users
    end
  end

  private

  def process_single_user(user_id)
    user = User.find_by(id: user_id)
    unless user
      Rails.logger.warn "[YouTube::Snapshot] ❌ User ##{user_id} not found"
      return
    end

    Rails.logger.info "[YouTube::Snapshot] 🔄 Creating snapshots for user ##{user_id}"
    
    # Demo mode handling
    if demo_mode_active?
      create_demo_snapshots(user)
      return
    end

    subscription = user.subscriptions.active.find_by(platform: 'youtube')
    unless subscription
      Rails.logger.debug "[YouTube::Snapshot] ⏭️ User ##{user_id} has no active YouTube subscription"
      return
    end

    # Check credentials availability
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::Snapshot] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    create_real_snapshots(user, subscription)
  end

  def process_all_users
    Rails.logger.info "[YouTube::Snapshot] 🔄 Creating snapshots for all users"
    
    if demo_mode_active?
      # Process demo users only
      demo_users = User.joins(:subscriptions)
                       .where(subscriptions: { platform: 'youtube', active: true })
                       .limit(5)
      
      demo_users.find_each do |user|
        create_demo_snapshots(user)
      end
      return
    end

    # Check credentials availability
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::Snapshot] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    # Process all users with active YouTube subscriptions
    users_with_youtube = User.joins(:subscriptions)
                             .merge(Subscription.active.where(platform: 'youtube'))
                             .distinct

    snapshots_created = 0
    errors_encountered = 0

    users_with_youtube.find_each(batch_size: 50) do |user|
      begin
        subscription = user.subscriptions.active.find_by(platform: 'youtube')
        next unless subscription

        create_real_snapshots(user, subscription)
        snapshots_created += 1
        
      rescue => e
        errors_encountered += 1
        Rails.logger.error "[YouTube::Snapshot] ❌ Error creating snapshots for user ##{user.id}: #{e.message}"
      end
    end

    Rails.logger.info "[YouTube::Snapshot] ✅ Completed: #{snapshots_created} users processed, #{errors_encountered} errors"
  end

  def create_real_snapshots(user, subscription)
    service = YoutubeService.new(subscription)
    
    # Create snapshots for today and yesterday if they don't exist
    [Date.current, Date.yesterday].each do |date|
      begin
        existing_snapshot = YoutubeViewSnapshot.find_by(user: user, snapshot_date: date)
        
        # Skip if we already have a recent snapshot for this date
        if existing_snapshot && existing_snapshot.updated_at > 6.hours.ago
          Rails.logger.debug "[YouTube::Snapshot] ⏭️ Recent snapshot exists for user ##{user.id} on #{date}"
          next
        end

        # Get public stats from YouTube Data API (no OAuth required)
        stats = service.get_public_stats
        
        if stats && stats[:total_views]
          snapshot = YoutubeViewSnapshot.find_or_initialize_by(
            user: user,
            snapshot_date: date
          )
          
          snapshot.assign_attributes(
            total_views: stats[:total_views],
            source: 'data_api'
          )
          
          if snapshot.save
            Rails.logger.info "[YouTube::Snapshot] ✅ Created snapshot for user ##{user.id} on #{date}: #{stats[:total_views]} views"
          else
            Rails.logger.warn "[YouTube::Snapshot] ⚠️ Failed to save snapshot for user ##{user.id}: #{snapshot.errors.full_messages}"
          end
        else
          Rails.logger.debug "[YouTube::Snapshot] 📭 No stats available for user ##{user.id} on #{date}"
        end
        
      rescue Google::Apis::RateLimitError => e
        Rails.logger.warn "[YouTube::Snapshot] 🚫 Quota exhausted for user ##{user.id}: #{e.message}"
        break # Stop processing this user
        
      rescue => e
        Rails.logger.error "[YouTube::Snapshot] ❌ Error creating snapshot for user ##{user.id} on #{date}: #{e.message}"
      end
    end
  end

  def create_demo_snapshots(user)
    Rails.logger.info "[YouTube::Snapshot] 🎭 Creating demo snapshots for user ##{user.id}"
    
    # Create realistic demo snapshots for the last few days
    [Date.current, Date.yesterday, 2.days.ago.to_date].each do |date|
      begin
        snapshot = YoutubeViewSnapshot.find_or_initialize_by(
          user: user,
          snapshot_date: date
        )
        
        # Skip if snapshot already exists and is recent
        if snapshot.persisted? && snapshot.updated_at > 1.hour.ago
          next
        end
        
        # Generate realistic demo data with growth patterns
        base_views = 45_000 + (Date.current - date).to_i * 500 + rand(-1000..2000)
        
        snapshot.assign_attributes(
          total_views: base_views,
          source: 'data_api'
        )
        
        if snapshot.save
          Rails.logger.info "[YouTube::Snapshot] 🎭 Created demo snapshot for user ##{user.id} on #{date}: #{base_views} views"
        end
        
      rescue => e
        Rails.logger.error "[YouTube::Snapshot] ❌ Error creating demo snapshot for user ##{user.id}: #{e.message}"
      end
    end

    # Also ensure we have some analytics snapshots for dashboard integration
    begin
      subscription = user.subscriptions.active.find_by(platform: 'youtube')
      if subscription
        today = Date.current
        analytics_snapshot = subscription.analytics_snapshots.find_or_initialize_by(
          snapshot_date: today
        )
        
        if analytics_snapshot.new_record? || analytics_snapshot.updated_at < 1.hour.ago
          analytics_snapshot.assign_attributes(
            follower_count: 1_200 + rand(-50..100),
            total_views: 45_000 + rand(-2000..5000),
            total_likes: 2_500 + rand(-100..300),
            revenue_cents: (500 + rand(-50..150)) * 100
          )
          analytics_snapshot.save
          
          Rails.logger.info "[YouTube::Snapshot] 🎭 Updated analytics snapshot for user ##{user.id}"
        end
      end
    rescue => e
      Rails.logger.error "[YouTube::Snapshot] ❌ Error creating analytics snapshot for user ##{user.id}: #{e.message}"
    end
  end

  def demo_mode_active?
    ENV['DEMO_MODE'] == 'true' || ENV['CREATORHUB_DEMO_MODE'] == 'true'
  end

  def youtube_credentials_available?
    api_key = ENV['YOUTUBE_API_KEY'] || Rails.application.credentials.dig(:youtube, :api_key)
    
    api_key.present? && !api_key.include?('placeholder')
  end
end 