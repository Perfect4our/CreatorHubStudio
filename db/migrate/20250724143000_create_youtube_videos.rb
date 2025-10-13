class CreateYoutubeVideos < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_videos do |t|
      t.references :subscription, null: false, foreign_key: true
      t.string     :video_id,   null: false
      t.string     :title,      null: false
      t.text       :description
      t.integer    :view_count
      t.integer    :like_count
      t.integer    :comment_count
      t.datetime   :published_at
      t.string     :thumbnail_url

      t.timestamps
    end
    add_index :youtube_videos, [ :subscription_id, :video_id ], unique: true
  end
end
