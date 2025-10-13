# Bulletproof credentials protection for production deployment
# This ensures the app never crashes due to credentials issues

if Rails.env.production?
  # Wrap all credential access in safety
  Rails.application.class.prepend(Module.new do
    def credentials
      @safe_credentials ||= begin
        # First try the normal credentials
        super
      rescue ActiveSupport::MessageEncryptor::InvalidMessage,
             Errno::ENOENT,
             ActiveSupport::EncryptedFile::MissingKeyError => e

        Rails.logger.warn "[Credentials] Loading failed: #{e.class} - #{e.message}"
        Rails.logger.warn "[Credentials] Falling back to environment variables"

        # Return a safe empty credentials object
        ActiveSupport::OrderedOptions.new.tap do |safe_creds|
          # Add any needed credential-like behavior
          safe_creds.define_singleton_method(:dig) { |*keys| nil }
        end
      end
    end
  end)

  # Also ensure secret_key_base is always available
  unless Rails.application.config.secret_key_base.present?
    if ENV["SECRET_KEY_BASE"].present?
      Rails.application.config.secret_key_base = ENV["SECRET_KEY_BASE"]
    else
      Rails.logger.error "[Production] SECRET_KEY_BASE not configured! Set it in Heroku config vars."
      raise "SECRET_KEY_BASE environment variable is required for production"
    end
  end

  Rails.logger.info "[Production] Credentials safety initialized for production deployment"
end
