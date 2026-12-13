Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.img_src :self, :data
    policy.script_src :self
    policy.style_src :self, :unsafe_inline
    policy.object_src :none
    policy.base_uri :none
    policy.frame_ancestors :self
    policy.report_uri ENV["CSP_REPORT_URI"] if ENV["CSP_REPORT_URI"]
  end

  config.content_security_policy_nonce_generator = ->(request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[ script-src ]
  config.content_security_policy_report_only = ENV["CSP_REPORT_ONLY"] == "true"
end
