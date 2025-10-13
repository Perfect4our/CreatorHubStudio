# frozen_string_literal: true

# DashboardReadiness
# Purpose: Provide consistent "ready" computation across all status endpoints.
# Rule: Dashboard is ready when EITHER:
#   a) has_data is true AND last_update is fresh (<= freshness_minutes), OR
#   b) critical_jobs_complete is true
module DashboardReadiness
  extend ActiveSupport::Concern

  # freshness_minutes: how recent last_update must be to consider cached data "ready"
  def compute_dashboard_readiness(has_data:, last_update:, critical_jobs_complete:, freshness_minutes: 15)
    now = Time.current
    fresh = false
    ready = false

    if last_update.respond_to?(:to_time)
      fresh = (now - last_update.to_time) <= freshness_minutes.minutes
    elsif last_update.is_a?(String)
      begin
        t = Time.parse(last_update)
        fresh = (now - t) <= freshness_minutes.minutes
      rescue => e
        Rails.logger.debug("[DashboardReadiness] Failed to parse last_update: #{e.message}")
        fresh = false
      end
    end

    # Rule: ready if fresh data exists OR critical jobs are complete
    ready = (has_data && fresh) || critical_jobs_complete

    {
      ready: ready,
      fresh: fresh,
      ready_since: (ready ? now.iso8601 : nil),
      freshness_minutes: freshness_minutes
    }
  end
end

