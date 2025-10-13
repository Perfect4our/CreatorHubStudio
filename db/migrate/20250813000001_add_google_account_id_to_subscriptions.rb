class AddGoogleAccountIdToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :google_account_id, :string
    add_index :subscriptions, [ :user_id, :google_account_id, :platform ], name: 'idx_subscriptions_user_google_platform'
  end
end
