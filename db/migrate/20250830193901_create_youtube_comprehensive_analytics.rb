class CreateYoutubeComprehensiveAnalytics < ActiveRecord::Migration[8.0]
  def change
    create_table :youtube_comprehensive_analytics do |t|
      t.references :user, null: false, foreign_key: true
      t.references :subscription, null: false, foreign_key: true
      t.date :date
      t.integer :views
      t.float :estimated_minutes_watched
      t.float :average_view_duration
      t.float :average_view_percentage
      t.integer :subscribers_gained
      t.integer :subscribers_lost
      t.integer :likes
      t.integer :dislikes
      t.integer :shares
      t.integer :comments
      t.integer :playlist_adds
      t.integer :playlist_removes
      t.float :annotation_ctr
      t.float :annotation_close_rate
      t.decimal :estimated_revenue
      t.json :traffic_sources
      t.json :demographics
      t.json :geography
      t.json :device_breakdown
      t.json :search_terms

      t.timestamps
    end
  end
end
