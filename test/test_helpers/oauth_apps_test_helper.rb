module OAuthAppsTestHelper
  APPS = {
    google: { "GOOGLE_CLIENT_ID" => "google-app", "GOOGLE_CLIENT_SECRET" => "google-secret" },
    microsoft: { "MICROSOFT_CLIENT_ID" => "app-id", "MICROSOFT_CLIENT_SECRET" => "app-secret" },
    hubspot: { "HUBSPOT_CLIENT_ID" => "connector-id", "HUBSPOT_CLIENT_SECRET" => "connector-secret" }
  }.freeze

  private
    def with_oauth_apps(*apps, &)
      with_env(oauth_app_settings(*apps), &)
    end

    def stub_oauth_apps(*apps)
      stub_env oauth_app_settings(*apps)
    end

    def oauth_app_settings(*apps)
      apps.map { APPS.fetch(it) }.reduce(:merge)
    end
end
