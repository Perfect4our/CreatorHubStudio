# frozen_string_literal: true

require "net/http"
require "json"

# Google OAuth client for token exchange with PKCE
module Google
  class AuthError < StandardError; end

  class OauthClient
    TOKEN_URI = URI("https://oauth2.googleapis.com/token")

    def initialize(client_id:, client_secret:, redirect_uri:)
      @client_id = client_id
      @client_secret = client_secret
      @redirect_uri = redirect_uri
    end

    # Exchanges authorization code for tokens using PKCE
    # Returns: {access_token:, refresh_token:, expires_in:, scope:, id_token:, token_type:, raw:}
    def exchange_code!(code:, code_verifier:)
      form = {
        client_id: @client_id,
        client_secret: @client_secret,
        redirect_uri: @redirect_uri,
        grant_type: "authorization_code",
        code: code,
        code_verifier: code_verifier
      }

      res = Net::HTTP.post_form(TOKEN_URI, form)
      raise Google::AuthError, "token http #{res.code}" unless res.is_a?(Net::HTTPSuccess)

      json = JSON.parse(res.body) rescue {}
      at = json["access_token"]
      raise Google::AuthError, "no access_token" unless at

      {
        access_token:  at,
        refresh_token: json["refresh_token"],
        expires_in:    json["expires_in"],
        scope:         json["scope"],
        id_token:      json["id_token"],
        token_type:    json["token_type"],
        raw:           json
      }
    end
  end
end
