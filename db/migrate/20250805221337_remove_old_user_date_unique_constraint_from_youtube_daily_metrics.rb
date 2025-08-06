class RemoveOldUserDateUniqueConstraintFromYoutubeDailyMetrics < ActiveRecord::Migration[8.0]
  def change
    # Remove the old unique constraint that prevents multiple channels per user from having data on the same date
    remove_index :youtube_daily_metrics, name: "index_yt_daily_metrics_on_user_and_date", if_exists: true
  end
end
