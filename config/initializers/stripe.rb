Rails.application.configure do
  # Stripe Configuration - Credentials Priority with Fallback
  if Rails.env.test?
    # Use placeholder key for tests
    Stripe.api_key = "sk_test_placeholder_key"
  else
    # For development and production: prioritize credentials, fallback to ENV variables
    begin
      if Rails.env.production?
        # Production: Use live keys from credentials first
        Stripe.api_key = Rails.application.credentials.dig(:stripe, :secret_key) ||
                         Rails.application.credentials.dig(:stripe, :live_secret_key) ||
                         ENV["STRIPE_SECRET_KEY"] ||
                         Rails.application.credentials.dig(:stripe, :test_secret_key)
      else
        # Development: Use test keys from credentials first
        Stripe.api_key = Rails.application.credentials.dig(:stripe, :test_secret_key) ||
                         Rails.application.credentials.dig(:stripe, :secret_key) ||
                         ENV["STRIPE_SECRET_KEY"] ||
                         "sk_test_placeholder_key"
      end

      # Validate the key is properly set - check for placeholder patterns
      if Stripe.api_key.blank? ||
         Stripe.api_key.include?("placeholder") ||
         Stripe.api_key.include?("your_actual") ||
         Stripe.api_key.end_with?("_here") ||
         Stripe.api_key.match?(/sk_test_[a-zA-Z0-9_]*here$/) ||
         Stripe.api_key == "sk_test_placeholder_key"
        Rails.logger.error "❌ No valid Stripe key configured for #{Rails.env} environment - found placeholder: #{Stripe.api_key&.gsub(/.{10,}/, '***')}"
        Stripe.api_key = "sk_test_placeholder_key"
      elsif Rails.env.production? && Stripe.api_key&.start_with?("sk_test_")
        Rails.logger.warn "[Warning] Using test Stripe key in production - configure live keys for production use"
      end

    rescue => e
      Rails.logger.error "Failed to load Stripe credentials: #{e.message}"
      Stripe.api_key = ENV["STRIPE_SECRET_KEY"] || "sk_test_placeholder_key"
    end
  end

  # Configure publishable key for views - same priority logic
  begin
    if Rails.env.production?
      Rails.application.config.stripe_publishable_key =
        Rails.application.credentials.dig(:stripe, :publishable_key) ||
        Rails.application.credentials.dig(:stripe, :live_publishable_key) ||
        ENV["STRIPE_PUBLISHABLE_KEY"] ||
        Rails.application.credentials.dig(:stripe, :test_publishable_key) ||
        "pk_test_placeholder_key"
    else
      Rails.application.config.stripe_publishable_key =
        Rails.application.credentials.dig(:stripe, :test_publishable_key) ||
        Rails.application.credentials.dig(:stripe, :publishable_key) ||
        ENV["STRIPE_PUBLISHABLE_KEY"] ||
        "pk_test_placeholder_key"
    end
  rescue => e
    Rails.logger.error "Failed to load Stripe publishable key: #{e.message}"
    Rails.application.config.stripe_publishable_key = ENV["STRIPE_PUBLISHABLE_KEY"] || "pk_test_placeholder_key"
  end

  # Log the key being used (partially hidden for security)
  if Stripe.api_key && !Stripe.api_key.include?("placeholder")
    masked_key = Stripe.api_key[0..7] + "..." + Stripe.api_key[-4..-1]
    Rails.logger.info "[OK] Stripe initialized with key: #{masked_key} (#{Rails.env})"
  elsif Stripe.api_key&.include?("placeholder")
    Rails.logger.warn "[Warning] Stripe using placeholder key - configure real keys for full functionality"
  end

  # Validate and log publishable key status
  pub_key = Rails.application.config.stripe_publishable_key
  if pub_key&.include?("placeholder") ||
     pub_key&.include?("your_actual") ||
     pub_key&.include?("_here") ||
     pub_key&.match?(/pk_test_[a-zA-Z0-9_]*here$/)
    Rails.logger.warn "[Warning] Stripe publishable key not configured - found placeholder: #{pub_key&.gsub(/.{10,}/, '***')}"
    Rails.application.config.stripe_publishable_key = "pk_test_placeholder_key"
  else
    masked_pub_key = pub_key[0..7] + "..." + pub_key[-4..-1]
    Rails.logger.info "[OK] Stripe publishable key configured: #{masked_pub_key}"
  end
end
