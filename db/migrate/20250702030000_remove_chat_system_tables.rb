class RemoveChatSystemTables < ActiveRecord::Migration[8.0]
  def up
    drop_table :user_memories if table_exists?(:user_memories)
    drop_table :strategy_profiles if table_exists?(:strategy_profiles)
  end
  
  def down
    # We'll recreate these tables when we rebuild the chat system
  end
end 