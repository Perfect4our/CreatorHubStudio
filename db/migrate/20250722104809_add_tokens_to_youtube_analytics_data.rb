class AddTokensToYoutubeAnalyticsData < ActiveRecord::Migration[8.0]
  def change
    add_column :youtube_analytics_data, :access_token, :text
    add_column :youtube_analytics_data, :refresh_token, :text
    add_column :youtube_analytics_data, :expires_at, :datetime
  end
end
