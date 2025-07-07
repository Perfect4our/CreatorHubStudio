class AddInsightTextToYoutubeViewSpikes < ActiveRecord::Migration[7.0]
  def change
    add_column :youtube_view_spikes, :insight_text, :text
  end
end 