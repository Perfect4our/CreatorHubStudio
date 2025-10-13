class AddCacheVersionToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :cache_version, :integer, default: 1, null: false
  end
end
