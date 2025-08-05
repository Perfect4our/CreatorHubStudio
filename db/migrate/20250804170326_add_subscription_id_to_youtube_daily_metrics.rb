class AddSubscriptionIdToYoutubeDailyMetrics < ActiveRecord::Migration[8.0]
  def change
    add_column :youtube_daily_metrics, :subscription_id, :bigint
    
    # Add indexes for performance
    add_index :youtube_daily_metrics, :subscription_id
    add_index :youtube_daily_metrics, [:subscription_id, :analytics_date], unique: true
    
    # Add foreign key constraint
    add_foreign_key :youtube_daily_metrics, :subscriptions, column: :subscription_id
  end
end
