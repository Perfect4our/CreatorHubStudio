source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.0.2"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use Redis for cache, queue, and cable in production
# These solid gems are commented out for cloud deployment compatibility
# gem "solid_cache"
# gem "solid_queue"
# gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Load environment variables from .env file
gem "dotenv", "~> 3.1"

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# gem "image_processing", "~> 1.2"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # Performance monitoring and N+1 query detection
  gem "bullet"
  gem "rack-mini-profiler"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
  # For controller testing with assigns and assert_template
  gem "rails-controller-testing"
end

gem "devise", "~> 4.9"
gem "sidekiq", "~> 8.0"
gem "sidekiq-scheduler"
gem "httparty", "~> 0.23.1"
gem "chartkick", "~> 5.2"
gem "redis", "~> 5.4"
gem "connection_pool", "~> 2.4"
gem "stripe", "~> 12.0"
gem "rack-cors"

# For AI-powered YouTube spike insights
gem "openai", "~> 0.33.0"

gem "parallel"

# Google API client – YouTube Analytics v2
gem "google-apis-youtube_analytics_v2", "~> 0.18.0"
gem "google-api-client", "~> 0.53.0"

# PDF generation
gem "wicked_pdf"
gem "wkhtmltopdf-binary"

# CSV export (part of Ruby standard library, but ensure it's available)
# gem 'csv' - Not needed, part of Ruby standard library
