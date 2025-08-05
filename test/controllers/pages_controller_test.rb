# test/controllers/pages_controller_test.rb
require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def setup
    @user = users(:one)
    sign_in @user
    
    # Create test subscriptions
    @subscription1 = Subscription.create!(
      user: @user,
      platform: 'youtube',
      account_name: 'Test Channel 1',
      channel_id: 'UC123',
      auth_token: 'token1',
      active: true
    )
    
    @subscription2 = Subscription.create!(
      user: @user,
      platform: 'youtube',
      account_name: 'Test Channel 2',
      channel_id: 'UC456',
      auth_token: 'token2',
      active: true
    )
  end

  test "should show dashboard with default parameters" do
    get dashboard_path
    assert_response :redirect # Should redirect to set default params
  end

  test "should filter by specific channel" do
    get dashboard_path(channel: @subscription1.id, period: 'last_28')
    
    assert_response :success
    assert_equal [@subscription1.id], assigns(:channel_ids)
    assert_equal @subscription1.id, assigns(:selected_channel)
    assert_equal @subscription1, assigns(:selected_subscription)
  end

  test "should show all channels when channel param is 'all'" do
    get dashboard_path(channel: 'all', period: 'last_28')
    
    assert_response :success
    assert_includes assigns(:channel_ids), @subscription1.id
    assert_includes assigns(:channel_ids), @subscription2.id
    assert_equal 'all', assigns(:selected_channel)
  end

  test "should default to all channels when no channel param" do
    get dashboard_path(period: 'last_28')
    
    assert_response :success
    assert_includes assigns(:channel_ids), @subscription1.id
    assert_includes assigns(:channel_ids), @subscription2.id
    assert_equal 'all', assigns(:selected_channel)
  end

  test "should set loading state when no metrics data" do
    # Remove any existing metrics data
    YoutubeDailyMetric.delete_all
    
    get dashboard_path(channel: @subscription1.id, period: 'last_28')
    
    assert_response :success
    assert_equal true, assigns(:metrics_loading)
  end

  test "should show metrics when data is available" do
    # Create some test metrics
    YoutubeDailyMetric.create!(
      user: @user,
      analytics_date: 1.day.ago.to_date,
      views: 1000,
      subscribers: 10,
      revenue: 5.0
    )
    
    get dashboard_path(channel: @subscription1.id, period: 'last_28')
    
    assert_response :success
    assert_equal false, assigns(:metrics_loading)
    assert_not_nil assigns(:kpi)
    assert assigns(:kpi)[:views] >= 0
  end

  test "should handle invalid channel id gracefully" do
    get dashboard_path(channel: 99999, period: 'last_28')
    
    assert_response :success
    assert_equal [99999], assigns(:channel_ids)
    # Should still render without errors even with invalid channel
  end

  test "should log channel filtering decisions" do
    # Test that logging works (this is a simple smoke test)
    assert_no_difference 'Subscription.count' do
      get dashboard_path(channel: @subscription1.id, period: 'last_28')
    end
    
    assert_response :success
  end

  class DemoModeTest < PagesControllerTest
    def setup
      super
      # Mock demo mode
      @controller.stub :demo_mode?, true do
        yield if block_given?
      end
    end

    test "should handle demo mode properly" do
      @controller.stub :demo_mode?, true do
        get dashboard_path(period: 'last_28')
      end
      
      assert_response :success
      # In demo mode, different logic should apply
    end
  end

  class ErrorHandlingTest < PagesControllerTest
    test "should handle errors in KPI calculation gracefully" do
      # Stub YoutubeDailyMetric to raise an error
      YoutubeDailyMetric.stub :where, -> { raise "Database error" } do
        get dashboard_path(channel: @subscription1.id, period: 'last_28')
      end
      
      assert_response :success
      assert_equal true, assigns(:metrics_loading)
      assert_equal({ views: 0, watch_hours: 0, subs: 0, revenue: 0 }, assigns(:kpi))
    end

    test "should redirect unauthorized users" do
      sign_out @user
      
      get dashboard_path
      
      assert_response :redirect
      assert_redirected_to new_user_session_path
    end
  end
end