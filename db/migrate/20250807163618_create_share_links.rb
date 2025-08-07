class CreateShareLinks < ActiveRecord::Migration[8.0]
  def change
    create_table :share_links do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token
      t.datetime :expires_at
      t.json :dashboard_data

      t.timestamps
    end
    add_index :share_links, :token
  end
end
