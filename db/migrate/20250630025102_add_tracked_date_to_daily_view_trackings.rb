class AddTrackedDateToDailyViewTrackings < ActiveRecord::Migration[8.0]
  def change
    add_column :daily_view_trackings, :tracked_date, :date
  end
end
