class CreateYoutubeAnalyticsRefreshJobs < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_analytics_refresh_jobs do |t|
      t.references :user, null: false, foreign_key: true
      t.string :status, null: false, default: 'pending'
      t.text :message
      t.string :job_id
      t.timestamps
    end

    add_index :youtube_analytics_refresh_jobs, :status
    add_index :youtube_analytics_refresh_jobs, :job_id
    add_index :youtube_analytics_refresh_jobs, :created_at
  end
end
