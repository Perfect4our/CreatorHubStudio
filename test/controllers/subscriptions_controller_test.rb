# test/controllers/subscriptions_controller_test.rb
require "test_helper"

class SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def setup
    @user = users(:one) # Assuming you have a users fixture
    sign_in @user
  end

  class YoutubeCallbackTest < SubscriptionsControllerTest
    def setup
      super
      # Mock the YouTube service
      @youtube_service_mock = Minitest::Mock.new
      YoutubeService.stub :new, @youtube_service_mock do
        yield if block_given?
      end
    end

    test "should redirect immediately after successful token exchange" do
      # Mock successful token exchange
      token_data = {
        'access_token' => 'test_access_token',
        'refresh_token' => 'test_refresh_token',
        'expires_in' => 3600,
        'scope' => 'https://www.googleapis.com/auth/youtube.readonly'
      }
      
      @youtube_service_mock.expect :exchange_code_for_token, token_data, [String, String]
      
      # Mock job enqueueing
              FetchYoutubeDataJob.stub :perform_async, true do
          FetchYoutubeVideosJob.stub :perform_async, true do
          YoutubeService.stub :new, @youtube_service_mock do
            get auth_youtube_callback_path, params: { code: 'test_code' }
          end
        end
      end
      
      assert_response :redirect
      assert_redirected_to dashboard_path(channel: assigns(:subscription)&.id)
      assert_match /✅ Connected.*Loading data/, flash[:notice]
    end

    test "should handle missing authorization code" do
      get auth_youtube_callback_path
      
      assert_response :redirect
      assert_redirected_to subscriptions_path
      assert_match /authorization was cancelled/, flash[:alert]
    end

    test "should handle token exchange failure" do
      @youtube_service_mock.expect :exchange_code_for_token, -> { raise "Token exchange failed" }, [String, String]
      
      YoutubeService.stub :new, @youtube_service_mock do
        get auth_youtube_callback_path, params: { code: 'test_code' }
      end
      
      assert_response :redirect
      assert_redirected_to subscriptions_path
      assert_match /Failed to connect YouTube account/, flash[:alert]
    end

    test "should enqueue background jobs after token storage" do
      token_data = {
        'access_token' => 'test_access_token',
        'refresh_token' => 'test_refresh_token',
        'expires_in' => 3600,
        'scope' => 'https://www.googleapis.com/auth/youtube.readonly'
      }
      
      @youtube_service_mock.expect :exchange_code_for_token, token_data, [String, String]
      
      # Expect background jobs to be enqueued
      assert_enqueued_with(job: FetchYoutubeDataJob) do
        assert_enqueued_with(job: FetchYoutubeVideosJob) do
          YoutubeService.stub :new, @youtube_service_mock do
            get auth_youtube_callback_path, params: { code: 'test_code' }
          end
        end
      end
    end

    test "should store subscription with pending discovery values" do
      token_data = {
        'access_token' => 'test_access_token',
        'refresh_token' => 'test_refresh_token',
        'expires_in' => 3600,
        'scope' => 'https://www.googleapis.com/auth/youtube.readonly'
      }
      
      @youtube_service_mock.expect :exchange_code_for_token, token_data, [String, String]
      
              FetchYoutubeDataJob.stub :perform_async, true do
          FetchYoutubeVideosJob.stub :perform_async, true do
          YoutubeService.stub :new, @youtube_service_mock do
            assert_difference('@user.subscriptions.count') do
              get auth_youtube_callback_path, params: { code: 'test_code' }
            end
          end
        end
      end
      
      subscription = @user.subscriptions.last
      assert_equal 'youtube', subscription.platform
      assert_equal 'test_access_token', subscription.auth_token
      assert_equal 'test_refresh_token', subscription.refresh_token
      assert_equal 'YouTube Account', subscription.account_name
      assert_equal 'pending_discovery', subscription.channel_id
      assert_equal true, subscription.active
    end
  end
end