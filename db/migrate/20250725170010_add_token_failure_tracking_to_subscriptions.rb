class AddTokenFailureTrackingToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :token_refresh_failures, :integer, default: 0
    add_column :subscriptions, :last_error, :text
    
    # Add index for querying subscriptions with failures
    add_index :subscriptions, :token_refresh_failures
  end
end
