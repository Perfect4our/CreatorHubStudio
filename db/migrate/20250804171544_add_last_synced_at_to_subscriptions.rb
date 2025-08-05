class AddLastSyncedAtToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :last_synced_at, :datetime
  end
end
