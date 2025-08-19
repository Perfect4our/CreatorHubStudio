class DuplicateSubscriptionDetector
  def self.detect_and_report(user)
    new(user).detect_and_report
  end
  
  def self.cleanup_duplicates(user, dry_run: true)
    new(user).cleanup_duplicates(dry_run: dry_run)
  end

  def initialize(user)
    @user = user
  end

  def detect_and_report
    Rails.logger.info "[DuplicateDetector] 🔍 Scanning user #{@user.id} for duplicate subscriptions..."
    
    results = {
      youtube: detect_youtube_duplicates,
      tiktok: detect_tiktok_duplicates,
      total_duplicates: 0
    }
    
    results[:total_duplicates] = results[:youtube][:duplicates].count + results[:tiktok][:duplicates].count
    
    if results[:total_duplicates] > 0
      Rails.logger.warn "[DuplicateDetector] 🚨 Found #{results[:total_duplicates]} duplicate subscriptions for user #{@user.id}"
    else
      Rails.logger.info "[DuplicateDetector] ✅ No duplicate subscriptions found for user #{@user.id}"
    end
    
    results
  end

  def cleanup_duplicates(dry_run: true)
    results = detect_and_report
    
    return results if dry_run
    
    Rails.logger.info "[DuplicateDetector] 🧹 Starting cleanup of duplicate subscriptions..."
    
    cleaned_count = 0
    
    # Clean up YouTube duplicates
    results[:youtube][:duplicates].each do |channel_id, subscriptions|
      cleaned_count += cleanup_youtube_duplicates(subscriptions)
    end
    
    # Clean up TikTok duplicates  
    results[:tiktok][:duplicates].each do |account_name, subscriptions|
      cleaned_count += cleanup_tiktok_duplicates(subscriptions)
    end
    
    Rails.logger.info "[DuplicateDetector] 🧹 Cleaned up #{cleaned_count} duplicate subscriptions"
    
    results[:cleaned_count] = cleaned_count
    results
  end

  private

  def detect_youtube_duplicates
    youtube_subs = @user.subscriptions.where(platform: 'youtube').includes(:user)
    
    duplicates = {}
    
    # Group by channel_id
    by_channel = youtube_subs.group_by(&:channel_id)
    by_channel.each do |channel_id, subs|
      if subs.count > 1 && channel_id.present?
        duplicates[channel_id] = subs
        Rails.logger.warn "[DuplicateDetector] 🚨 YouTube Channel #{channel_id}: #{subs.count} subscriptions"
        subs.each do |sub|
          Rails.logger.warn "[DuplicateDetector]   - ID #{sub.id}: #{sub.account_name} (active: #{sub.active}, created: #{sub.created_at})"
        end
      end
    end
    
    # Also check by google_account_id
    by_google = youtube_subs.select { |s| s.google_account_id.present? }.group_by(&:google_account_id)
    by_google.each do |google_id, subs|
      if subs.count > 1
        # Only report if not already reported by channel_id
        unless duplicates.values.flatten.include?(subs.first)
          duplicates["google_#{google_id}"] = subs
          Rails.logger.warn "[DuplicateDetector] 🚨 Google Account #{google_id}: #{subs.count} subscriptions"
        end
      end
    end
    
    {
      total: youtube_subs.count,
      active: youtube_subs.select(&:active).count,
      inactive: youtube_subs.reject(&:active).count,
      duplicates: duplicates
    }
  end

  def detect_tiktok_duplicates
    tiktok_subs = @user.subscriptions.where(platform: 'tiktok').includes(:user)
    
    duplicates = {}
    
    # Group by account_name
    by_account = tiktok_subs.group_by(&:account_name)
    by_account.each do |account_name, subs|
      if subs.count > 1 && account_name.present?
        duplicates[account_name] = subs
        Rails.logger.warn "[DuplicateDetector] 🚨 TikTok Account #{account_name}: #{subs.count} subscriptions"
        subs.each do |sub|
          Rails.logger.warn "[DuplicateDetector]   - ID #{sub.id}: active: #{sub.active}, created: #{sub.created_at}"
        end
      end
    end
    
    {
      total: tiktok_subs.count,
      active: tiktok_subs.select(&:active).count,
      inactive: tiktok_subs.reject(&:active).count,
      duplicates: duplicates
    }
  end

  def cleanup_youtube_duplicates(subscriptions)
    # Keep the most recent active subscription, or most recent if none active
    keeper = subscriptions.select(&:active).max_by(&:updated_at) || subscriptions.max_by(&:updated_at)
    
    to_remove = subscriptions - [keeper]
    
    Rails.logger.info "[DuplicateDetector] 🧹 YouTube cleanup - keeping subscription #{keeper.id}, removing #{to_remove.map(&:id)}"
    
    to_remove.each do |subscription|
      Rails.logger.info "[DuplicateDetector] 🧹 Removing duplicate YouTube subscription #{subscription.id}: #{subscription.account_name}"
      
      # Mark inactive and clear credentials
      subscription.update_columns(
        active: false,
        auth_token: nil,
        refresh_token: nil,
        expires_at: nil,
        updated_at: Time.current
      )
      
      # Enqueue cleanup job
      DisconnectSubscriptionJob.perform_async(subscription.id, true)
    end
    
    to_remove.count
  end

  def cleanup_tiktok_duplicates(subscriptions)
    # Keep the most recent active subscription, or most recent if none active
    keeper = subscriptions.select(&:active).max_by(&:updated_at) || subscriptions.max_by(&:updated_at)
    
    to_remove = subscriptions - [keeper]
    
    Rails.logger.info "[DuplicateDetector] 🧹 TikTok cleanup - keeping subscription #{keeper.id}, removing #{to_remove.map(&:id)}"
    
    to_remove.each do |subscription|
      Rails.logger.info "[DuplicateDetector] 🧹 Removing duplicate TikTok subscription #{subscription.id}: #{subscription.account_name}"
      
      # Mark inactive
      subscription.update_columns(
        active: false,
        updated_at: Time.current
      )
      
      # Enqueue cleanup job
      DisconnectSubscriptionJob.perform_async(subscription.id, true)
    end
    
    to_remove.count
  end
end
