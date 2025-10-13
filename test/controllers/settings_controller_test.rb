require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:one)
    sign_in @user
  end

  test "should get index" do
    get settings_index_url
    assert_response :success
  end

  test "should get update" do
    get settings_update_url
    assert_response :success
  end
end
