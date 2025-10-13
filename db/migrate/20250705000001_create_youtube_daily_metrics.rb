class CreateYoutubeDailyMetrics < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_daily_metrics do |t|
      t.references :user, null: false, foreign_key: true
      t.date :analytics_date, null: false
      t.integer :views
      t.float :watch_time_hours
      t.integer :subscribers
      t.decimal :revenue, precision: 8, scale: 2
      t.integer :api_status, null: false, default: 0
      t.text :error_message

      t.timestamps
    end

    add_index :youtube_daily_metrics, [ :user_id, :analytics_date ], unique: true, name: 'index_yt_daily_metrics_on_user_and_date'
  end
end
