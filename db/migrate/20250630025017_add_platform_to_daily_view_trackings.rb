class AddPlatformToDailyViewTrackings < ActiveRecord::Migration[8.0]
  def change
    add_column :daily_view_trackings, :platform, :string
  end
end
