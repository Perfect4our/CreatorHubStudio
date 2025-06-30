class AddEnhancedFieldsToTikTokVideos < ActiveRecord::Migration[8.0]
  def change
    add_column :tik_tok_videos, :description, :text
    add_column :tik_tok_videos, :duration, :integer
    add_column :tik_tok_videos, :share_url, :string
    add_column :tik_tok_videos, :embed_html, :text
    add_column :tik_tok_videos, :embed_link, :string
    add_column :tik_tok_videos, :music_id, :string
    add_column :tik_tok_videos, :effect_ids, :text
    add_column :tik_tok_videos, :hashtag_names, :text
    add_column :tik_tok_videos, :username, :string
    add_column :tik_tok_videos, :region_code, :string
    add_column :tik_tok_videos, :engagement_rate, :decimal
  end
end
