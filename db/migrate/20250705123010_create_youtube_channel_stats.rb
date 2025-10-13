class CreateYoutubeChannelStats < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_channel_stats do |t|
      t.references :user, null: false, foreign_key: true
      t.string :channel_id, null: false
      t.datetime :fetched_at, null: false

      t.integer :total_views
      t.integer :watch_time_minutes
      t.integer :subscribers_gained
      t.integer :revenue_cents

      t.timestamps
    end

    add_index :youtube_channel_stats, [ :user_id, :channel_id ], unique: true, name: 'index_yt_channel_stats_on_user_and_channel'
  end
end
