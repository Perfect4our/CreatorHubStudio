# config/initializers/sidekiq.rb

# This initializer configures Sidekiq server and scheduler.
# It ensures that the recurring jobs defined in config/recurring.yml are loaded when the application starts.
Sidekiq.configure_server do |config|
  config.on(:startup) do
    schedule_file = "config/sidekiq_scheduler.yml"

    if File.exist?(schedule_file)
      Sidekiq.schedule = YAML.load_file(schedule_file)
      Sidekiq::Scheduler.reload_schedule!
    end
  end
end

# Client-side configuration (optional, but good practice to have)
Sidekiq.configure_client do |config|
  # Any client-specific config, like connection pools, can go here.
end

# Allow the schedule to be updated dynamically without restarting the server.
# This is useful if you were to build a UI for managing scheduled jobs.
Sidekiq::Scheduler.dynamic = true 