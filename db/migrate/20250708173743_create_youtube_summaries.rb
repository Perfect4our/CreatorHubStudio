class CreateYoutubeSummaries < ActiveRecord::Migration[8.0]
  def change
    create_table :youtube_summaries do |t|
      t.references :user, null: false, foreign_key: true
      t.bigint :views
      t.float :views_delta
      t.float :watch_time_hours
      t.float :watch_time_delta
      t.integer :subscribers
      t.float :subscribers_delta
      t.float :revenue
      t.float :revenue_delta
      t.datetime :fetched_at

      t.timestamps
    end
  end
end
