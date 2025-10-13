class AddFieldsToYoutubeDailyMetrics < ActiveRecord::Migration[7.0]
  def change
    change_table :youtube_daily_metrics, bulk: true do |t|
      t.string :channel_id
      t.date :date
      t.integer :watch_time_minutes
      t.integer :revenue_cents
      t.string :source
      t.string :status
    end

    add_index :youtube_daily_metrics, [ :channel_id, :date ], name: 'index_yt_daily_metrics_on_channel_and_date'
  end
end
