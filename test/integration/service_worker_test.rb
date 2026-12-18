require "test_helper"

class ServiceWorkerTest < ActionDispatch::IntegrationTest
  test "the service worker is served from the root, so it covers every account" do
    get "/service-worker.js"

    assert_response :success
    assert_includes response.body, "/preview.json"
  end
end
