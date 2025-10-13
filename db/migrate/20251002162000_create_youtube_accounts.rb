# frozen_string_literal: true

# Create youtube_accounts table for secure Google token storage and state tracking.

class CreateYoutubeAccounts < ActiveRecord::Migration[8.0]
  def change
    create_table :youtube_accounts do |t|
      t.references :user, null: false, foreign_key: true, index: true

      t.string   :google_uid, index: true
      t.text     :access_token
      t.text     :refresh_token
      t.datetime :expires_at
      t.text     :scope
      t.jsonb    :token_meta, null: false, default: {}

      t.string   :connection_state, null: false, default: "disconnected"

      t.timestamps
    end

    add_index :youtube_accounts, [:user_id, :google_uid]
  end
end


