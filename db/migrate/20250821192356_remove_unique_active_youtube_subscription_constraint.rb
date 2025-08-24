class RemoveUniqueActiveYoutubeSubscriptionConstraint < ActiveRecord::Migration[8.0]
  def change
    # Remove the unique constraint that prevented multiple active YouTube subscriptions per user
    # This enables true multi-channel support for YouTube
    remove_index :subscriptions, name: 'index_subscriptions_unique_active_youtube_per_user'
    
    Rails.logger.info "✅ Removed unique constraint - users can now connect multiple YouTube channels"
  end
end
