class AddManualSubscriberOverrideToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :manual_subscriber_override, :boolean, default: false
    add_column :subscriptions, :manual_subscriber_override_at, :datetime
    add_column :subscriptions, :manual_override_count, :bigint
    
    add_index :subscriptions, :manual_subscriber_override
  end
end

