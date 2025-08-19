class AddInitialSyncNeededToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :initial_sync_needed, :boolean, default: true, null: false
  end
end
