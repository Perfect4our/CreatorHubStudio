class CreateYoutubeViewSpikes < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_view_spikes do |t|
      t.references :user, null: false, foreign_key: true
      t.date :analytics_date, null: false
      t.string :spike_type, null: false # 'up' or 'down'
      t.string :video_id
      t.text :message
      t.timestamps
    end

    add_index :youtube_view_spikes, [ :user_id, :analytics_date ], unique: true, name: 'index_yt_view_spikes_on_user_and_date'
  end
end
