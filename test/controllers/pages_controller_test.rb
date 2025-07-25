require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "should get home" do
    get pages_home_url
    assert_response :success
  end

  test "should get dashboard" do
    get pages_dashboard_url
    assert_response :success
  end

  test "dashboard shows correct label for last_7 range" do
    get pages_dashboard_url(range: 'last_7')
    assert_response :success
    # Ensure the dropdown button shows 'Last 7 Days'
    assert_select 'span[data-time-selector-target="selected"]', 'Last 7 Days'
  end
end
