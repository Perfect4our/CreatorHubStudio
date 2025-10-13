class CreateAiCacheEntries < ActiveRecord::Migration[7.1]
  def change
    create_table :ai_cache_entries do |t|
      t.references :user, null: false, foreign_key: true
      t.string :cache_key, null: false
      t.string :prompt_type, null: false
      t.text :prompt_content_hash, null: false
      t.text :response_content, null: false
      t.integer :token_count, default: 0
      t.decimal :cost_estimate, precision: 8, scale: 4, default: 0.0
      t.integer :hit_count, default: 0
      t.datetime :last_accessed_at
      t.datetime :expires_at

      t.timestamps
    end

    add_index :ai_cache_entries, [ :user_id, :cache_key ], unique: true
    add_index :ai_cache_entries, [ :user_id, :prompt_type ]
    add_index :ai_cache_entries, :expires_at
    add_index :ai_cache_entries, :last_accessed_at
  end
end
