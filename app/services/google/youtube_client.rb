# frozen_string_literal: true

require "net/http"
require "uri"
require "json"
require "zlib"

# Google::YoutubeClient - Resilient YouTube Data/Analytics API client with:
# - On-demand token refresh
# - Exponential backoff + jitter retry
# - Circuit breaker for rate limits
# - ETag support for unchanged data
module Google
  class YoutubeClient
    DATA_BASE = "https://www.googleapis.com/youtube/v3"
    ANALYTICS_BASE = "https://youtubeanalytics.googleapis.com/v2"

    def initialize(youtube_account:, logger: Rails.logger, cache: Rails.cache)
      @acct = youtube_account
      @logger = logger
      @cache = cache
    end

    # Public methods the jobs will use

    def fetch_channel_basic
      ensure_fresh_token!
      get_json("#{DATA_BASE}/channels", {
        part: "snippet,statistics",
        mine: "true"
      }, endpoint_key: "channels.list.mine")
    end

    def fetch_recent_videos(channel_id:, max_results: 25)
      ensure_fresh_token!
      get_json("#{DATA_BASE}/search", {
        part: "snippet",
        channelId: channel_id,
        order: "date",
        maxResults: max_results
      }, endpoint_key: "search.list.recent")
    end

    def fetch_analytics(metrics:, dimensions: "day", start_date:, end_date:, ids: "channel==MINE")
      ensure_fresh_token!
      get_json("#{ANALYTICS_BASE}/reports", {
        metrics: metrics,          # e.g., "views,estimatedMinutesWatched,subscribersGained"
        dimensions: dimensions,    # e.g., "day" or "hour"
        startDate: start_date,     # "YYYY-MM-DD"
        endDate: end_date,         # "YYYY-MM-DD"
        ids: ids
      }, endpoint_key: "analytics.reports")
    end

    # ============== internals ==============

    def ensure_fresh_token!
      if @acct.token_expiring_soon?(threshold: 120.seconds)
        refresh!
      end
    end

    def refresh!
      # Use the existing Google::OauthClient to refresh (grant_type=refresh_token)
      refresh_token = @acct.refresh_token
      raise Google::AuthError, "no refresh_token" if refresh_token.blank?
      uri = URI("https://oauth2.googleapis.com/token")
      res = Net::HTTP.post_form(uri, {
        client_id: ENV["GOOGLE_CLIENT_ID"],
        client_secret: ENV["GOOGLE_CLIENT_SECRET"],
        grant_type: "refresh_token",
        refresh_token: refresh_token
      })
      raise Google::AuthError, "refresh http #{res.code}" unless res.is_a?(Net::HTTPSuccess)
      json = JSON.parse(res.body) rescue {}
      at = json["access_token"] or raise Google::AuthError, "no access_token on refresh"
      expires_in = json["expires_in"].to_i
      @acct.update!(
        access_token: at,
        expires_at: Time.current + expires_in
      )
      @logger.info("[YT] token refreshed acct=#{@acct.id}")
    end

    def get_json(url, params, endpoint_key:)
      uri = URI(url)
      uri.query = URI.encode_www_form(params)

      # ETag support
      etag_key = etag_cache_key(endpoint_key, params)
      etag_val = @cache.read(etag_key)

      # Circuit breaker per user + endpoint
      breaker_key = "user:#{@acct.user_id}:#{endpoint_key}"

      CircuitBreaker.with(key: breaker_key) do
        RetryWithBackoff.call do |_attempt|
          req = Net::HTTP::Get.new(uri)
          req["Authorization"] = "Bearer #{@acct.access_token}"
          req["Accept"] = "application/json"
          req["If-None-Match"] = etag_val if etag_val.present?

          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          res = http.request(req)

          case res
          when Net::HTTPSuccess
            @cache.write(etag_key, res["ETag"]) if res["ETag"].present?
            body = JSON.parse(res.body) rescue {}
            return { status: :ok, etag_used: etag_val.present?, data: body }
          when Net::HTTPNotModified
            @logger.info("[YT] 304 not modified endpoint=#{endpoint_key}")
            return { status: :not_modified }
          when Net::HTTPUnauthorized
            @logger.info("[YT] 401 unauthorized; refreshing and retrying")
            refresh!
            raise "retry_after_refresh"
          when Net::HTTPTooManyRequests
            raise "rate_limited_429"
          else
            code = res.code.to_i
            if code >= 500
              raise "server_error_#{code}"
            else
              raise "http_#{code}"
            end
          end
        end
      end
    end

    def etag_cache_key(endpoint_key, params)
      digest = Zlib.crc32(params.sort_by { |k, _| k.to_s }.to_h.to_json).to_s
      "yt:etag:u#{@acct.user_id}:#{endpoint_key}:#{digest}"
    end
  end
end

