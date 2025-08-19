class AddUniqueActiveYoutubeSubscriptionConstraint < ActiveRecord::Migration[8.0]
  def change
    # Add unique constraint: only one active YouTube subscription per user
    # This prevents the production issue of multiple active subscriptions causing data mismatches
    add_index :subscriptions, [:user_id, :platform], 
              where: "active = true AND platform = 'youtube'",
              unique: true,
              name: 'index_subscriptions_unique_active_youtube_per_user'
    
    # Also add a more general constraint for other platforms if needed in the future
    add_index :subscriptions, [:user_id, :platform, :channel_id], 
              where: "active = true",
              unique: true,
              name: 'index_subscriptions_unique_active_per_user_platform_channel'
  end
end
