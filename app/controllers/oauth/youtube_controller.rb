# frozen_string_literal: true

# Oauth::YoutubeController
# Purpose: PKCE + state-secure Google OAuth v2 entrypoint and fast callback.
# Callback is designed to be <150ms: exchange token, persist, mark connecting, redirect with bootstrap UUID.

class Oauth::YoutubeController < ApplicationController
  before_action :require_user!

  def start
    return redirect_to legacy_entrypoint, alert: "Legacy flow active" unless OAUTH_V2_PIPELINE

    # Multi-account / reconnect support: if account_id provided, update existing; else create new
    account = if params[:account_id].present?
      current_user.youtube_accounts.find_by(id: params[:account_id])
    else
      current_user.youtube_accounts.build
    end

    if account
      account.connection_state = "connecting"
      account.save!
      session[:reconnect_account_id] = account.id
      Rails.logger.info("[OAuth::YouTube] Starting OAuth for account_id=#{account.id} (reconnect=#{params[:account_id].present?})")
    end

    session[:oauth_state_expires_at] = 5.minutes.from_now.to_i
    session[:oauth_state] = SecureRandom.base58(32)
    verifier = PKCE.verifier
    session[:pkce_verifier] = verifier

    auth_url = build_auth_url(state: session[:oauth_state], code_challenge: PKCE.challenge(verifier))
    redirect_to auth_url
  end

  def callback
    return head :bad_request unless OAUTH_V2_PIPELINE

    if session[:oauth_state].blank? || params[:state] != session[:oauth_state] ||
       Time.now.to_i > (session[:oauth_state_expires_at].to_i)
      reset_oauth_session_keys
      redirect_to dashboard_path, alert: "Authorization expired. Please try again." and return
    end

    client = Google::OauthClient.new(
      client_id: ENV["GOOGLE_CLIENT_ID"],
      client_secret: ENV["GOOGLE_CLIENT_SECRET"],
      redirect_uri: auth_youtube_v2_callback_url
    )

    tokens = client.exchange_code!(code: params[:code], code_verifier: session[:pkce_verifier])

    # Use reconnect_account_id if present (reconnect flow), else find or create by google_uid
    reconnect_id = session.delete(:reconnect_account_id)
    account = if reconnect_id.present?
      current_user.youtube_accounts.find_by(id: reconnect_id) || 
        YoutubeAccount.find_or_initialize_by(user_id: current_user.id, external_uid: extract_uid(tokens))
    else
      YoutubeAccount.find_or_initialize_by(user_id: current_user.id, external_uid: extract_uid(tokens))
    end

    account.access_token  = tokens[:access_token]
    account.refresh_token = tokens[:refresh_token] if tokens[:refresh_token].present?
    account.expires_at    = Time.current + tokens[:expires_in].to_i
    account.scope         = tokens[:scope]
    account.token_meta    = (tokens[:raw] || {}).except("access_token", "refresh_token")
    account.connection_state = "connecting"
    account.save!
    
    Rails.logger.info("[OAuth::YouTube] Saved account_id=#{account.id} (reconnect=#{reconnect_id.present?})")

    bootstrap_uuid = SecureRandom.uuid
    Rails.cache.write("bootstrap:#{bootstrap_uuid}", { user_id: current_user.id, youtube_account_id: account.id }, expires_in: 5.minutes)

    reset_oauth_session_keys
    redirect_to dashboard_path(bootstrap: bootstrap_uuid)
  rescue Google::AuthError => e
    reset_oauth_session_keys
    Rails.logger.warn("[OAuth] youtube callback failed: #{e.message}")
    redirect_to dashboard_path, alert: "Google authorization failed. Please try again."
  end

  private

  def build_auth_url(state:, code_challenge:)
    base = "https://accounts.google.com/o/oauth2/v2/auth"
    params = {
      client_id: ENV["GOOGLE_CLIENT_ID"],
      redirect_uri: auth_youtube_v2_callback_url,
      response_type: "code",
      access_type: "offline",
      include_granted_scopes: "true",
      scope: [
        "https://www.googleapis.com/auth/youtube.readonly",
        "https://www.googleapis.com/auth/yt-analytics.readonly"
      ].join(" "),
      state: state,
      code_challenge: code_challenge,
      code_challenge_method: "S256"
    }
    "#{base}?#{params.to_query}"
  end

  def extract_uid(tokens)
    nil # ok for Phase 1; later phases may parse id_token
  end

  def reset_oauth_session_keys
    session.delete(:oauth_state)
    session.delete(:oauth_state_expires_at)
    session.delete(:pkce_verifier)
  end

  def legacy_entrypoint
    "/auth/youtube"
  end

  def require_user!
    redirect_to root_path unless current_user
  end
end
