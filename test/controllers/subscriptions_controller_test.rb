# test/controllers/subscriptions_controller_test.rb
require "test_helper"

class SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def setup
    @user = users(:one) # Assuming you have a users fixture
    sign_in @user
  end

  class YoutubeCallbackTest < SubscriptionsControllerTest
    test "should handle missing authorization code" do
      get auth_youtube_callback_path
      assert_response :redirect
      # Redirect path may include query params for status tracking
      assert_match %r{/subscriptions}, response.headers["Location"]
    end

    test "should handle token exchange failure" do
      # Without valid token, should redirect back
      get auth_youtube_callback_path, params: { code: "invalid_test_code" }
      assert_response :redirect
      assert_match %r{/subscriptions}, response.headers["Location"]
    end
  end
end
