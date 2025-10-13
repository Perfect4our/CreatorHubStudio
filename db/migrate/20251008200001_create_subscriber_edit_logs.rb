class CreateSubscriberEditLogs < ActiveRecord::Migration[8.0]
  def change
    create_table :subscriber_edit_logs do |t|
      t.references :subscription, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.bigint :old_count, null: false
      t.bigint :new_count, null: false
      t.string :reason, default: 'manual_edit'
      t.text :notes
      t.timestamps
    end
    
    add_index :subscriber_edit_logs, [:subscription_id, :created_at]
    add_index :subscriber_edit_logs, [:user_id, :created_at]
  end
end

