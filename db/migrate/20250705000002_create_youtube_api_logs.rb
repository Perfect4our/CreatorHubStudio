class CreateYoutubeApiLogs < ActiveRecord::Migration[7.0]
  def change
    create_table :youtube_api_logs do |t|
      t.references :user, null: false, foreign_key: true
      t.string :operation, null: false
      t.date :analytics_date
      t.text :error_message
      t.jsonb :metadata

      t.timestamps
    end

    add_index :youtube_api_logs, :operation
    add_index :youtube_api_logs, :analytics_date
  end
end 