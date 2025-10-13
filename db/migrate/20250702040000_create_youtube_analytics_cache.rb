class CreateYoutubeAnalyticsCache < ActiveRecord::Migration[7.1]
  def change
    create_table :youtube_analytics_data do |t|
      t.references :subscription, null: false, foreign_key: true
      t.string :channel_id, null: false
      t.date :date, null: false
      t.integer :views, default: 0
      t.integer :subscribers_gained, default: 0
      t.integer :subscribers_lost, default: 0
      t.integer :net_subscribers, default: 0
      t.decimal :estimated_revenue, precision: 10, scale: 4, default: 0.0
      t.decimal :ad_revenue, precision: 10, scale: 4, default: 0.0
      t.decimal :red_revenue, precision: 10, scale: 4, default: 0.0
      t.integer :estimated_minutes_watched, default: 0
      t.text :raw_analytics_data # Store original JSON for future reference
      t.datetime :fetched_at, null: false
      t.timestamps

      # Ensure one record per subscription per date
      t.index [ :subscription_id, :date ], unique: true
      t.index [ :channel_id, :date ]
      t.index :date
      t.index :fetched_at
    end

    # Add analytics cache status to subscriptions
    add_column :subscriptions, :last_analytics_sync, :datetime
    add_column :subscriptions, :analytics_data_available, :boolean, default: false
    add_column :subscriptions, :analytics_sync_error, :text
    add_index :subscriptions, :last_analytics_sync
  end
end
