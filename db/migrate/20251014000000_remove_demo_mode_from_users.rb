class RemoveDemoModeFromUsers < ActiveRecord::Migration[8.0]
  def change
    remove_column :users, :demo_mode, :boolean, default: false, null: false
  end
end
