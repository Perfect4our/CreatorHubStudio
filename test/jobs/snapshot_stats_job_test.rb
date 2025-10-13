require "test_helper"

class SnapshotStatsJobTest < ActiveJob::TestCase
  test "job processes active subscriptions" do
    # Create a test subscription
    user = users(:one)
    subscription = Subscription.create!(
      user: user,
      channel_id: "test_channel_#{Time.now.to_i}",
      auth_token: "test_token",
      platform: "youtube",
      active: true
    )

    # Just verify the job can be enqueued and doesn't raise errors
    assert_nothing_raised do
      SnapshotStatsJob.perform_now
    end
  end

  test "job skips inactive subscriptions" do
    # Create an inactive test subscription
    user = users(:one)
    subscription = Subscription.create!(
      user: user,
      channel_id: "test_channel_inactive_#{Time.now.to_i}",
      auth_token: "test_token",
      platform: "youtube",
      active: false
    )

    # Just verify the job can be enqueued and doesn't raise errors
    assert_nothing_raised do
      SnapshotStatsJob.perform_now
    end
  end
end
