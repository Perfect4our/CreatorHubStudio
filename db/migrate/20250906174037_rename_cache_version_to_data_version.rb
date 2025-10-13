class RenameCacheVersionToDataVersion < ActiveRecord::Migration[8.0]
  def change
    rename_column :subscriptions, :cache_version, :data_version
  end
end
