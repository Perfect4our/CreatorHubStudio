# frozen_string_literal: true

require "uri"
require "rack/utils"

# OauthSyncSession - Concern for handling SyncSession creation after OAuth callbacks
# Automatically creates/reuses SyncSessions and enqueues orchestrator jobs
module OauthSyncSession
  extend ActiveSupport::Concern

  # Call this in an after_action for your OAuth callbacks.
  # It will:
  #  - detect provider from action name (youtube_callback/tiktok_callback)
  #  - discover an external_account_id if available
  #  - create or reuse a recent SyncSession for the current_user+provider
  #  - enqueue the orchestrator job (YouTube only in this phase)
  #  - append sync_session_id (+status, +orchestrated=1) to the redirect URL
  #
  # Idempotent & safe: if already orchestrated or no redirect, this is a no-op.
  def append_sync_session_to_oauth_redirect
    # Must be a redirect and a logged-in user
    return unless respond_to?(:current_user)
    return unless current_user
    return unless response&.redirect?

    # If the redirect already has sync_session_id or we marked it as orchestrated, bail.
    begin
      uri = URI.parse(response.location.to_s)
      q   = Rack::Utils.parse_nested_query(uri.query.to_s)
      return if q["sync_session_id"].present? || q["orchestrated"].to_s == "1"
    rescue URI::InvalidURIError
      return
    end

    provider = detect_oauth_provider_from_action
    return unless provider # only operate on known providers

    external_id = discover_external_account_id

    session = create_or_reuse_sync_session!(
      user: current_user,
      provider: provider,
      external_account_id: external_id
    )

    enqueue_orchestrator_for(provider: provider, sync_session_id: session.id)

    # Merge our params into the existing redirect location
    q["sync_session_id"] = session.id
    # Keep your legacy param for backward-compat with existing loaders
    q["status"] ||= "loading_youtube" if provider == "youtube"
    q["orchestrated"] = "1"
    uri.query = q.to_query
    self.response.location = uri.to_s
  rescue => e
    Rails.logger.error("[OAuthSync] append_sync_session_to_oauth_redirect failed: #{e.class}: #{e.message}")
    # Do not raise; OAuth success should still land the user on dashboard even if we fail to tag a session.
  end

  private

  # Infer provider from the action name, e.g. youtube_callback/tiktok_callback
  def detect_oauth_provider_from_action
    an = action_name.to_s
    return "youtube" if an.include?("youtube")
    return "tiktok"  if an.include?("tiktok")
    nil
  end

  # Best-effort discovery of external account id created by your callback.
  # Tries common places without coupling to a specific schema.
  def discover_external_account_id
    # 1) @subscription object created/updated by your callback?
    if defined?(@subscription) && @subscription
      # Try common attribute names in priority order
      %i[
        external_account_id
        youtube_channel_id
        channel_id
        provider_uid
        uid
        external_id
      ].each do |attr|
        return @subscription.public_send(attr) if @subscription.respond_to?(attr) && @subscription.public_send(attr).present?
      end
    end
    # 2) Params fallback commonly emitted by OAuth handlers or your frontend
    %w[channel_id youtube_channel_id resource_id external_account_id].each do |k|
      return params[k] if params[k].present?
    end
    nil
  end

  # Create or reuse a recent SyncSession for the same user+provider(+external_id).
  # "Recent" window keeps us from spamming sessions if user bounces back and forth quickly.
  def create_or_reuse_sync_session!(user:, provider:, external_account_id:)
    scope = user.sync_sessions.where(provider: provider)
    scope = scope.where(external_account_id: external_account_id) if external_account_id.present?
    recent = scope.where(status: %w[queued running]).where("created_at >= ?", 10.minutes.ago).order(created_at: :desc).first
    return recent if recent

    user.sync_sessions.create!(
      provider: provider,
      external_account_id: external_account_id,
      status: "queued",
      progress: 0,
      meta: {}
    )
  end

  # Kick the orchestrator job for the provider.
  # In this phase we support YouTube; TikTok can be added later similarly.
  def enqueue_orchestrator_for(provider:, sync_session_id:)
    case provider
    when "youtube"
      if defined?(Pipeline::YoutubeSyncJob)
        Pipeline::YoutubeSyncJob.perform_async(sync_session_id)
      else
        Rails.logger.warn("[OAuthSync] YoutubeSyncJob not defined; skipping enqueue")
      end
    else
      Rails.logger.info("[OAuthSync] Orchestrator for provider=#{provider} not wired in Phase 2.3")
    end
  end
end
