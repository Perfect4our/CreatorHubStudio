class AddVelocityTrackingToSubscriptions < ActiveRecord::Migration[8.0]
  def change
    add_column :subscriptions, :hourly_subscriber_velocity, :float
    add_column :subscriptions, :last_velocity_check, :datetime
  end
end
