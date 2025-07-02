class CreateCleanChatSystem < ActiveRecord::Migration[8.0]
  def change
    # Strategy Profiles - Different conversation contexts
    create_table :strategy_profiles do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.text :memory_summary, default: ""
      t.boolean :is_default, default: false
      t.json :settings, default: {}
      t.timestamps
    end
    
    # User Memories - Persistent conversation memory
    create_table :user_memories do |t|
      t.references :user, null: false, foreign_key: true
      t.references :strategy_profile, null: false, foreign_key: true
      t.string :memory_type, null: false, default: 'conversation'
      t.text :content, null: false
      t.json :metadata, default: {}
      t.timestamps
    end
    
    # Add indexes for performance
    add_index :strategy_profiles, [:user_id, :is_default]
    add_index :strategy_profiles, :name
    add_index :user_memories, [:user_id, :strategy_profile_id]
    add_index :user_memories, [:strategy_profile_id, :memory_type]
    add_index :user_memories, [:user_id, :created_at]
  end
end 