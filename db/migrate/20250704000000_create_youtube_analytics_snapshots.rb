class CreateYoutubeAnalyticsSnapshots < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_analytics_snapshots do |t|
      t.references :user, null: false, foreign_key: true
      t.string :platform, null: false
      t.date :analytics_date, null: false
      t.integer :views, null: false, default: 0
      t.float :watch_time_hours, null: false, default: 0.0
      t.integer :subscribers_gained, null: false, default: 0
      t.decimal :estimated_revenue_usd, precision: 8, scale: 2, null: false, default: "0.0"
      t.jsonb :raw_payload
      t.datetime :fetched_at, null: false

      t.timestamps
    end

    add_index :youtube_analytics_snapshots, [ :user_id, :platform, :analytics_date ], unique: true, name: 'index_youtube_snapshots_on_user_platform_date'
    add_index :youtube_analytics_snapshots, :analytics_date
  end
end
