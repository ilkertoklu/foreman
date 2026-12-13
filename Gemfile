source "https://rubygems.org"

gem "rails", "~> 8.1.4"
gem "propshaft"
gem "sqlite3", ">= 2.1"
gem "puma", ">= 5.0"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"
gem "bootsnap", require: false
gem "kamal", require: false
gem "thruster", require: false

gem "tzinfo-data", platforms: %i[ windows jruby ]

gem "ruby_llm", "~> 2.2.3"
gem "mxc", ">= 0.4.1"
gem "commonmarker", "~> 3.0"
gem "fugit", "~> 1.11"
gem "rubyzip", "~> 3.0", require: "zip"
gem "pdf-reader", "~> 2.16", require: false
gem "web-push", "~> 3.1"
gem "ruby-vips", "~> 2.2", require: false

group :development, :test do
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "bundler-audit", require: false
  gem "brakeman", require: false
  gem "rubocop-rails-omakase", require: false
end

group :development do
  gem "web-console"
end

group :test do
  gem "capybara"
  gem "cuprite"
  gem "caxlsx", "~> 4.5"
end

gem "hotwire-spark", "~> 0.1.13", group: :development
