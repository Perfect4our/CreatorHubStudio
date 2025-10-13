class CreateYoutubeViewSnapshots < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_view_snapshots do |t|
      t.references :user, null: false, foreign_key: true
      t.date :snapshot_date, null: false
      t.integer :total_views, null: false
      t.string :source, null: false # 'data_api' or 'analytics_api'
      t.timestamps
    end
    add_index :youtube_view_snapshots, [ :user_id, :snapshot_date ], unique: true
  end
end
