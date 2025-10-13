# frozen_string_literal: true

# Create connected_accounts table for polymorphic multi-platform support
class CreateConnectedAccounts < ActiveRecord::Migration[7.1]
  def change
    create_table :connected_accounts do |t|
      t.references :user, null: false, foreign_key: true
      t.string :type # STI discriminator for YoutubeAccount, TikTokAccount, etc.
      t.string :platform, null: false # e.g. "youtube", "tiktok"
      t.string :external_uid # google_uid, tiktok_uid, etc.
      t.text :access_token
      t.text :refresh_token
      t.datetime :expires_at
      t.text :scope
      t.jsonb :token_meta, default: {}
      t.string :connection_state, null: false, default: "disconnected"
      t.timestamps
    end

    add_index :connected_accounts, [:user_id, :platform, :external_uid], 
              unique: true, 
              name: "idx_connected_accounts_user_platform_uid"
    add_index :connected_accounts, :type
  end
end

