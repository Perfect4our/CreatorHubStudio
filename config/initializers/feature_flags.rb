# frozen_string_literal: true

# Feature flags initializer
# Purpose: Centralize rollout toggles for new pipelines. Keep values environment-driven.

OAUTH_V2_PIPELINE = ActiveModel::Type::Boolean.new.cast(
  ENV.fetch("OAUTH_V2_PIPELINE", false)
)


