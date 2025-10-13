class RenameAiCacheEntryCacheKeyToKeyHash < ActiveRecord::Migration[8.0]
  def change
    # Remove the old index if it exists
    if index_exists?(:ai_cache_entries, [:user_id, :cache_key])
      remove_index :ai_cache_entries, name: 'index_ai_cache_entries_on_user_id_and_cache_key'
    end
    
    # Rename the column
    rename_column :ai_cache_entries, :cache_key, :key_hash
    
    # Add the new index if it doesn't exist
    unless index_exists?(:ai_cache_entries, [:user_id, :key_hash])
      add_index :ai_cache_entries, [:user_id, :key_hash], unique: true, name: 'index_ai_cache_entries_on_user_id_and_key_hash'
    end
  end
end
