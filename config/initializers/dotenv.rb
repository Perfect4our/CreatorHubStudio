# Load environment variables from .env files
# This ensures all environment variables are available to the application

if Rails.env.development? || Rails.env.test?
  require "dotenv"

  # Load .env files in order of priority
  env_files = [
    Rails.root.join(".env.local"),     # Local overrides (gitignored)
    Rails.root.join(".env"),           # Main environment file
    Rails.root.join("env.example")     # Fallback with defaults
  ]

  # Only load files that exist
  existing_files = env_files.select { |file| File.exist?(file) }

  if existing_files.any?
    Dotenv.load(*existing_files)
    Rails.logger.info "[Config] Loaded environment variables from: #{existing_files.map(&:basename).join(', ')}"
  else
    Rails.logger.warn "[Warning]  No .env files found. Create .env from env.example template."
  end
end

# Set default values for missing environment variables to prevent errors
ENV["TIKTOK_CLIENT_KEY"] ||= "development_placeholder"
ENV["TIKTOK_CLIENT_SECRET"] ||= "development_placeholder"
ENV["INSTAGRAM_APP_ID"] ||= "development_placeholder"
ENV["INSTAGRAM_APP_SECRET"] ||= "development_placeholder"
ENV["TWITTER_API_KEY"] ||= "development_placeholder"
ENV["TWITTER_API_SECRET"] ||= "development_placeholder"
ENV["FACEBOOK_APP_ID"] ||= "development_placeholder"
ENV["FACEBOOK_APP_SECRET"] ||= "development_placeholder"
ENV["LINKEDIN_CLIENT_ID"] ||= "development_placeholder"
ENV["LINKEDIN_CLIENT_SECRET"] ||= "development_placeholder"
ENV["TWITCH_CLIENT_ID"] ||= "development_placeholder"
ENV["TWITCH_CLIENT_SECRET"] ||= "development_placeholder"
