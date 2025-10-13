class CreateOrFixSyncSessions < ActiveRecord::Migration[7.1]
  def change
    unless table_exists?(:sync_sessions)
      create_table :sync_sessions do |t|
        t.references :user, null: false, foreign_key: true
        t.string :provider, null: false
        t.string :external_account_id
        t.string :status, null: false, default: "queued" # queued|running|succeeded|failed
        t.integer :progress, null: false, default: 0     # 0..100
        t.jsonb :meta, null: false, default: {}
        t.string :error
        t.datetime :started_at
        t.datetime :finished_at
        t.timestamps
      end
      add_index :sync_sessions, [ :user_id, :status ]
    else
      add_reference :sync_sessions, :user, null: false, foreign_key: true unless column_exists?(:sync_sessions, :user_id)
      add_column :sync_sessions, :provider, :string, null: false, default: "google" unless column_exists?(:sync_sessions, :provider)
      change_column_default :sync_sessions, :provider, from: nil, to: "google" if column_exists?(:sync_sessions, :provider)

      add_column :sync_sessions, :external_account_id, :string unless column_exists?(:sync_sessions, :external_account_id)
      add_column :sync_sessions, :status, :string, null: false, default: "queued" unless column_exists?(:sync_sessions, :status)
      add_column :sync_sessions, :progress, :integer, null: false, default: 0 unless column_exists?(:sync_sessions, :progress)
      add_column :sync_sessions, :meta, :jsonb, null: false, default: {} unless column_exists?(:sync_sessions, :meta)
      add_column :sync_sessions, :error, :string unless column_exists?(:sync_sessions, :error)
      add_column :sync_sessions, :started_at, :datetime unless column_exists?(:sync_sessions, :started_at)
      add_column :sync_sessions, :finished_at, :datetime unless column_exists?(:sync_sessions, :finished_at)
      add_timestamps :sync_sessions, null: true unless column_exists?(:sync_sessions, :created_at)
      add_index :sync_sessions, [ :user_id, :status ] unless index_exists?(:sync_sessions, [ :user_id, :status ])
    end
  end
end
