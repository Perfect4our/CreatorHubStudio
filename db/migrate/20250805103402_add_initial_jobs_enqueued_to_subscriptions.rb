class AddInitialJobsEnqueuedToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :initial_jobs_enqueued, :boolean, default: false, null: false
  end
end
