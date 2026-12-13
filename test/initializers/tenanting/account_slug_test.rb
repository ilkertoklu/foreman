require "test_helper"

class AccountSlugTest < ActiveSupport::TestCase
  test "moves the account prefix from PATH_INFO to SCRIPT_NAME" do
    captured = call_with_path "/1000001/users"

    assert_equal "/1000001", captured[:script_name]
    assert_equal "/users", captured[:path_info]
    assert_equal accounts(:acme), captured[:account]
  end

  test "maps the bare prefix to the account root" do
    assert_equal "/", call_with_path("/1000001")[:path_info]
  end

  test "keeps the prefix but sets no account when the account doesn't exist" do
    captured = call_with_path "/9999999/users"

    assert_equal "/9999999", captured[:script_name]
    assert_nil captured[:account]
  end

  test "a number followed by other characters is not a prefix" do
    captured = call_with_path "/1000001abc"

    assert_equal "", captured[:script_name]
    assert_equal "/1000001abc", captured[:path_info]
  end

  test "leaves untenanted paths alone" do
    captured = call_with_path "/session/new"

    assert_equal "", captured[:script_name]
    assert_equal "/session/new", captured[:path_info]
    assert_nil captured[:account]
  end

  private
    def call_with_path(path)
      captured = {}
      app = ->(env) do
        captured.merge! script_name: env["SCRIPT_NAME"], path_info: env["PATH_INFO"], account: Current.account
        [ 200, {}, [ "ok" ] ]
      end

      AccountSlug::Extractor.new(app).call Rack::MockRequest.env_for(path, "action_dispatch.routes" => Rails.application.routes)
      captured
    end
end
