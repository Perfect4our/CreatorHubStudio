class AddLiveSubscriberTrackingToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :current_subscriber_count, :bigint, default: 0
    add_column :subscriptions, :daily_subscriber_gain, :integer, default: 0
    add_column :subscriptions, :daily_subscriber_loss, :integer, default: 0
    add_column :subscriptions, :subscriber_count_updated_at, :datetime
  end
end
