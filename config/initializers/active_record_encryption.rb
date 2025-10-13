# frozen_string_literal: true

# Active Record Encryption setup placeholder.
# Ensure credentials for Active Record Encryption are set in production.
# This file intentionally does not set keys. Rails will read from credentials/ENV.

Rails.application.config.to_prepare do
  # Skip encryption check in test environment
  next if Rails.env.test?

  begin
    creds = Rails.application.credentials
    configured = creds.dig(:active_record_encryption, :primary_key).present? &&
                 creds.dig(:active_record_encryption, :deterministic_key).present? &&
                 creds.dig(:active_record_encryption, :key_derivation_salt).present?

    if configured
      Rails.logger.info("[AR Encryption] ActiveRecord::Encryption configured")
    else
      Rails.logger.info("[AR Encryption] No encryption keys configured; encrypted attributes will not function in prod until set")
    end
  rescue => e
    Rails.logger.warn("[AR Encryption] Could not check encryption configuration: #{e.message}")
  end
end
