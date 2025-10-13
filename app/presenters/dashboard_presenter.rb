# frozen_string_literal: true

# DashboardPresenter
# Purpose: Provide SAFE, no-raise data for /dashboard when nothing is loaded yet.
# - No network/API calls here.
# - Only pull already-available models with defensive nil handling.
# - Expose a flat hash for the view to consume without assuming presence.
class DashboardPresenter
  attr_reader :user, :account, :cache

  # user: current_user
  # account: currently active/selected account (may be nil on first visit)
  # cache: Rails.cache by default; injectable for tests
  def initialize(user:, account:, cache: Rails.cache, params: {})
    @user    = user
    @account = account
    @cache   = cache
    @params  = params || {}
  end

  # Returns a plain Hash used by the view. Keep key names stable.
  def to_h
    {
      current_user_id: user&.id,
      account_id: account&.id,
      account_platform: safe_platform,
      # Minimal KPI surface — always present, safe defaults
      kpis: {
        subscribers: safe_number(fetch_cached(:subscribers) || account&.try(:subscribers_count)),
        views_48h:  safe_number(fetch_cached(:views_48h)),
        est_revenue_48h: safe_number(fetch_cached(:est_revenue_48h))
      },
      # For charts: keep arrays present even if empty
      charts: {
        views_over_time: fetch_cached(:views_over_time) || []
      },
      # UX helpers
      blank_state: blank_state?,
      sync: sync_state
    }
  rescue => e
    Rails.logger.error("[DashboardPresenter] to_h error: #{e.class} #{e.message}")
    {
      current_user_id: user&.id,
      account_id: account&.id,
      account_platform: safe_platform,
      kpis: { subscribers: 0, views_48h: 0, est_revenue_48h: 0 },
      charts: { views_over_time: [] },
      blank_state: true,
      sync: sync_state
    }
  end

  # Used by view to decide whether to show skeletons / connect CTA
  def blank_state?
    account.nil?
  end

  private

  def safe_platform
    account&.try(:platform).presence || "unknown"
  end

  def safe_number(n)
    Integer(n || 0)
  rescue
    0
  end

  def cache_key(key)
    uid = user&.id || "guest"
    aid = account&.id || "noacct"
    "dashboard:#{uid}:#{aid}:#{key}"
  end

  def fetch_cached(key)
    cache.read(cache_key(key))
  rescue => e
    Rails.logger.warn("[DashboardPresenter] Cache read failed for #{key}: #{e.message}")
    nil
  end

  # Read sync status from params if present (compatible with your redirect back)
  # e.g. /dashboard?...&status=loading_youtube&sync_session_id=123
  def sync_state
    {
      status: (@params["status"].presence || @params[:status].presence || "idle"),
      id: (@params["sync_session_id"].presence || @params[:sync_session_id].presence)
    }
  rescue => e
    Rails.logger.warn("[DashboardPresenter] sync_state error: #{e.message}")
    { status: "idle", id: nil }
  end
end
