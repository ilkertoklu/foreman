require "test_helper"

class ContentSecurityPolicyTest < ActionDispatch::IntegrationTest
  test "pages only run our own scripts, the importmap by nonce" do
    get new_session_path

    policy = response.headers["Content-Security-Policy"]
    nonce = policy[/script-src 'self' 'nonce-([^']+)'/, 1]
    assert nonce, policy
    assert_match "object-src 'none'", policy
    assert_no_match "form-action", policy, "OAuth connects post a form that redirects to the provider"

    assert_select "script[type=importmap][nonce=?]", nonce
    assert_select "script[type=module][nonce=?]", nonce
    assert_select "meta[name=csp-nonce][content=?]", nonce
  end

  test "pages load and send nothing to another origin" do
    get new_session_path

    assert_nil response.headers["Content-Security-Policy-Report-Only"]
    assert_equal [ "default-src 'self'", "img-src 'self' data:", "script-src 'self' 'nonce-'", "style-src 'self' 'unsafe-inline'",
                   "object-src 'none'", "base-uri 'none'", "frame-ancestors 'self'" ],
      response.headers["Content-Security-Policy"].gsub(/'nonce-[^']+'/, "'nonce-'").split("; ")
  end
end
