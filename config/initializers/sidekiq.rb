# config/initializers/sidekiq.rb

# Configure Redis connection options for Sidekiq
redis_config = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1") }

# Handle SSL certificate issues in production
if Rails.env.production? && ENV["REDIS_URL"]&.start_with?("rediss://")
  redis_config[:ssl_params] = { verify_mode: OpenSSL::SSL::VERIFY_NONE }
  Rails.logger.info "[Config] Sidekiq: Configuring Redis SSL with certificate verification disabled for production"
end

# Server-side configuration
Sidekiq.configure_server do |config|
  config.redis = redis_config

  config.on(:startup) do
    schedule_file = "config/sidekiq_scheduler.yml"

    if File.exist?(schedule_file)
      Sidekiq.schedule = YAML.load_file(schedule_file)
      Sidekiq::Scheduler.reload_schedule!
    end
  end
end

# Client-side configuration
Sidekiq.configure_client do |config|
  config.redis = redis_config
end

# Allow the schedule to be updated dynamically without restarting the server.
# This is useful if you were to build a UI for managing scheduled jobs.
Sidekiq::Scheduler.dynamic = true
