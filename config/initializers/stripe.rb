Rails.application.configure do
  # Stripe Configuration - Environment Variable Priority
  if Rails.env.test?
    # Use placeholder key for tests
    Stripe.api_key = 'sk_test_placeholder_key'
  elsif Rails.env.development?
    # For development, prioritize ENV variables, fallback to credentials
    Stripe.api_key = ENV['STRIPE_SECRET_KEY'] ||
                     Rails.application.credentials.dig(:stripe, :secret_key) ||
                     Rails.application.credentials.dig(:stripe, :test_secret_key) ||
                     'sk_test_placeholder_key'
  else
    # Production: Use environment variables first, then credentials
    begin
      Stripe.api_key = ENV['STRIPE_SECRET_KEY'] ||
                       Rails.application.credentials.dig(:stripe, :secret_key) ||
                       Rails.application.credentials.dig(:stripe, :test_secret_key)
      
      # Warn if using test key in production
      if Stripe.api_key&.start_with?('sk_test_')
        Rails.logger.warn "⚠️ Using test Stripe key in production - configure live keys for production use"
      elsif Stripe.api_key.blank?
        Rails.logger.error "❌ No Stripe key configured in production"
        Stripe.api_key = 'sk_test_placeholder_key'
      end
    rescue => e
      Rails.logger.error "Failed to load Stripe credentials: #{e.message}"
      Stripe.api_key = ENV['STRIPE_SECRET_KEY'] || 'sk_test_placeholder_key'
    end
  end
  
  # Configure publishable key for views
  Rails.application.config.stripe_publishable_key = ENV['STRIPE_PUBLISHABLE_KEY'] ||
                                                     Rails.application.credentials.dig(:stripe, :publishable_key) ||
                                                     Rails.application.credentials.dig(:stripe, :test_publishable_key) ||
                                                     'pk_test_placeholder_key'
  
  # Log the key being used (partially hidden for security)
  if Stripe.api_key && !Stripe.api_key.include?('placeholder')
    masked_key = Stripe.api_key[0..7] + '...' + Stripe.api_key[-4..-1]
    Rails.logger.info "✅ Stripe initialized with key: #{masked_key}"
  elsif Stripe.api_key&.include?('placeholder')
    Rails.logger.warn "⚠️ Stripe using placeholder key - configure real keys for full functionality"
  end
  
  # Log publishable key status
  if Rails.application.config.stripe_publishable_key&.include?('placeholder')
    Rails.logger.warn "⚠️ Stripe publishable key not configured"
  end
end 