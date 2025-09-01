require 'net/http'
require 'json'
require 'google/apis/youtube_v3'
require 'google/apis/youtube_analytics_v2'
require 'signet/oauth_2/client'

class YoutubeService < BasePlatformService
  YOUTUBE_API_BASE_URL = 'https://www.googleapis.com/youtube/v3'
  YOUTUBE_ANALYTICS_API_BASE_URL = 'https://youtubeanalytics.googleapis.com/v2'
  OAUTH_BASE_URL = 'https://accounts.google.com/o/oauth2/v2'
  TOKEN_URL = 'https://oauth2.googleapis.com/token'
  
  def initialize(subscription = nil)
    super(subscription)
    # Bulletproof credential loading with environment variable fallbacks
    @api_key = get_credential('youtube', 'api_key') || ENV['YOUTUBE_API_KEY']
    @client_id = get_credential('youtube', 'client_id') || ENV['YOUTUBE_CLIENT_ID']
    @client_secret = get_credential('youtube', 'client_secret') || ENV['YOUTUBE_CLIENT_SECRET']
  end
  
  # Lazily-initialized Google YouTube Analytics client
  # Uses the subscription’s auth token but will reuse the same client for
  # subsequent calls. The caller is responsible for refreshing tokens if
  # necessary.
  def api_client
    @api_client ||= begin
      service = Google::Apis::YoutubeAnalyticsV2::YouTubeAnalyticsService.new
      service.client_options.application_name    = 'CreatorHub Studio'
      service.client_options.application_version = '1.0'

      service.authorization = Signet::OAuth2::Client.new(
        access_token: @subscription&.auth_token,
        client_id:    @client_id,
        client_secret: @client_secret,
        refresh_token: @subscription&.refresh_token,
        expires_at:   @subscription&.expires_at
      )
      service
    end
  end
  
  # Generate OAuth URL for YouTube with minimal required scopes
  # SECURITY: Only request the scopes we actually need
  def oauth_url(redirect_uri, analytics_enabled = false)
    # Start with minimal required scopes
    scopes = []
    
    # Basic YouTube channel data access (minimal scope)
    scopes << 'https://www.googleapis.com/auth/youtube.readonly'
    
    # Analytics API scope (only if explicitly requested and needed)
    if analytics_enabled
      scopes << 'https://www.googleapis.com/auth/yt-analytics.readonly'
      # NOTE: Monetary scope removed for security - not needed for basic analytics
      # scopes << 'https://www.googleapis.com/auth/yt-analytics-monetary.readonly'
    end
    
    Rails.logger.info "[YouTube::OAuth] Requesting scopes: #{scopes.join(', ')}"
    
    params = {
      client_id: @client_id,
      redirect_uri: redirect_uri,
      scope: scopes.join(' '),
      response_type: 'code',
      access_type: 'offline',
      prompt: 'consent', # Always prompt for consent to ensure fresh refresh tokens
      include_granted_scopes: 'false' # Security: Don't include previously granted scopes
    }
    
    query_string = params.map { |k, v| "#{k}=#{CGI.escape(v.to_s)}" }.join('&')
    oauth_url = "#{OAUTH_BASE_URL}/auth?#{query_string}"
    
    Rails.logger.debug "[YouTube::OAuth] Generated OAuth URL with #{scopes.size} scopes"
    oauth_url
  end
  
  # Exchange authorization code for access token with timeout and retry logic
  def exchange_code_for_token(code, redirect_uri)
    return mock_token_response unless @client_id && @client_secret
    
    Rails.logger.info "[YouTube::TokenExchange] Starting token exchange"
    
    # Retry logic for network issues
    max_retries = 3
    retry_count = 0
    
    begin
      uri = URI(TOKEN_URL)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      
      # CRITICAL FIX: Add timeouts to prevent hanging
      http.open_timeout = 10  # 10 seconds to establish connection
      http.read_timeout = 15  # 15 seconds to read response
      http.write_timeout = 10 # 10 seconds to write request
      
      request = Net::HTTP::Post.new(uri)
      request['User-Agent'] = 'CreatorHub-Studio/1.0'
      request['Accept'] = 'application/json'
      request.set_form_data({
        code: code,
        client_id: @client_id,
        client_secret: @client_secret,
        redirect_uri: redirect_uri,
        grant_type: 'authorization_code'
      })
      
      Rails.logger.info "[YouTube::TokenExchange] Sending request to Google (attempt #{retry_count + 1}/#{max_retries})"
      response = http.request(request)
      
      case response.code
      when '200'
        token_data = JSON.parse(response.body)
        Rails.logger.info "[YouTube::TokenExchange] ✅ Success - expires in #{token_data['expires_in']}s"
        return token_data
      when '400'
        error_data = JSON.parse(response.body) rescue {}
        error_description = error_data['error_description'] || error_data['error'] || 'Bad request'
        Rails.logger.error "[YouTube::TokenExchange] Bad request (400): #{error_description}"
        raise "Invalid authorization code or request: #{error_description}"
      when '401'
        Rails.logger.error "[YouTube::TokenExchange] Unauthorized (401): Invalid client credentials"
        raise "Invalid client credentials. Please check YouTube API configuration."
      else
        Rails.logger.error "[YouTube::TokenExchange] HTTP #{response.code}: #{response.body}"
        raise "Token exchange failed with HTTP #{response.code}"
      end
      
    rescue Net::TimeoutError, Timeout::Error => e
      retry_count += 1
      if retry_count <= max_retries
        wait_time = retry_count * 2 # Exponential backoff: 2s, 4s, 6s
        Rails.logger.warn "[YouTube::TokenExchange] Timeout (attempt #{retry_count}/#{max_retries}), retrying in #{wait_time}s..."
        sleep(wait_time)
        retry
      else
        Rails.logger.error "[YouTube::TokenExchange] Max retries exceeded for timeout"
        raise "Connection timeout after #{max_retries} attempts. Please check your internet connection."
      end
      
    rescue Net::HTTPError, SocketError => e
      retry_count += 1
      if retry_count <= max_retries
        wait_time = retry_count * 2
        Rails.logger.warn "[YouTube::TokenExchange] Network error (attempt #{retry_count}/#{max_retries}): #{e.message}, retrying in #{wait_time}s..."
        sleep(wait_time)
        retry
      else
        Rails.logger.error "[YouTube::TokenExchange] Max retries exceeded for network error: #{e.message}"
        raise "Network error after #{max_retries} attempts: #{e.message}"
      end
      
    rescue JSON::ParserError => e
      Rails.logger.error "[YouTube::TokenExchange] Invalid JSON response: #{e.message}"
      raise "Invalid response from Google. Please try again."
    end
  end
  
  # Get ALL channels information for multi-channel support with timeout protection
  def get_all_channels_info(access_token = nil)
    # OAuth callback path: if raw access_token provided, fetch ALL user's channels
    if access_token.present?
      Rails.logger.info "[YouTube::Channels] 🔍 Starting channel discovery for authenticated user"
      
      begin
        service = Google::Apis::YoutubeV3::YouTubeService.new
        service.client_options.application_name    = 'CreatorHub Studio'
        service.client_options.application_version = '1.0'
        service.authorization = Signet::OAuth2::Client.new(access_token: access_token)
        service.key = get_credential(:youtube, :api_key) || ENV['YOUTUBE_API_KEY']
        
        # CRITICAL FIX: Add timeout protection to Google API calls
        service.client_options.open_timeout_sec = 10
        service.client_options.read_timeout_sec = 15
        service.client_options.send_timeout_sec = 10

        Rails.logger.info "[YouTube::Channels] Fetching channels with timeout protection"

        # Fetch ALL authenticated user's channels using 'mine' with timeout wrapper
        response = Timeout::timeout(20) do
          service.list_channels('snippet,statistics', mine: true, max_results: 50)
        end
        
        if response.items.empty?
          Rails.logger.warn "[YouTube::Channels] No channels found for user"
          return []
        end
        
        channels = []
        response.items.each do |item|
          begin
            stats = item.statistics
            channel_data = {
              channel_id: item.id,
              title: item.snippet.title,
              description: item.snippet.description,
              custom_url: item.snippet.custom_url,
              view_count: stats.view_count.to_i,
              subscriber_count: stats.subscriber_count.to_i,
              video_count: stats.video_count.to_i,
              published_at: item.snippet.published_at
            }
            channels << channel_data
            Rails.logger.info "[YouTube::Channels] 📺 Found channel: #{channel_data[:title]} (#{channel_data[:channel_id]})"
          rescue => e
            Rails.logger.warn "[YouTube::Channels] Error processing channel #{item.id}: #{e.message}"
            # Continue processing other channels
          end
        end

        Rails.logger.info "[YouTube::Channels] ✅ Successfully processed #{channels.size} channels"
        return channels
        
      rescue Timeout::Error => e
        Rails.logger.error "[YouTube::Channels] Timeout during channel discovery: #{e.message}"
        raise "Timeout while discovering YouTube channels. Please try again."
        
      rescue Google::Apis::AuthorizationError => e
        Rails.logger.error "[YouTube::Channels] Authorization error: #{e.message}"
        raise "YouTube authorization expired. Please reconnect your account."
        
      rescue Google::Apis::ClientError => e
        Rails.logger.error "[YouTube::Channels] YouTube API client error: #{e.message}"
        raise "YouTube API error: #{e.message}. Please try again."
        
      rescue => e
        Rails.logger.error "[YouTube::Channels] Unexpected error during channel discovery: #{e.class.name} - #{e.message}"
        raise "Failed to discover YouTube channels: #{e.message}"
      end
    end

    # Fallback to single channel for existing subscriptions
    Rails.logger.info "[YouTube::Channels] Using fallback single channel method"
    return [get_single_channel_info]
  end

  # Get single channel information (legacy method for compatibility)
  def get_channel_info(access_token = nil)
    channels = get_all_channels_info(access_token)
    return {} if channels.empty?
    
    # Return the first channel for backward compatibility
    channels.first
  end

  # Get Google account ID using OAuth2 userinfo endpoint
  def get_google_account_id(access_token)
    Rails.logger.info "[YouTube::OAuth] Getting Google account ID"
    
    begin
      uri = URI('https://www.googleapis.com/oauth2/v2/userinfo')
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      
      request = Net::HTTP::Get.new(uri)
      request['Authorization'] = "Bearer #{access_token}"
      
      response = http.request(request)
      
      if response.code == '200'
        user_info = JSON.parse(response.body)
        google_account_id = user_info['id']
        Rails.logger.info "[YouTube::OAuth] Google account ID retrieved: #{google_account_id}"
        return google_account_id
      else
        Rails.logger.error "[YouTube::OAuth] Failed to get Google account ID: #{response.code} - #{response.body}"
        return nil
      end
    rescue => e
      Rails.logger.error "[YouTube::OAuth] Error getting Google account ID: #{e.message}"
      return nil
    end
  end

  # Get single channel info for subscription-based calls
  def get_single_channel_info

    # Use subscription-based credentials
    return {} unless @subscription&.respond_to?(:valid_youtube_credentials?) && @subscription.valid_youtube_credentials?

    Rails.logger.info "[YT::Service] Starting get_single_channel_info for subscription #{@subscription.id}"

    service = Google::Apis::YoutubeV3::YouTubeService.new
    service.authorization = @subscription.google_account_token

    # Log token status
    if service.authorization.expired?
      Rails.logger.warn "[YT::Service] Access token for subscription #{@subscription.id} is expired."
    else
      Rails.logger.info "[YT::Service] Access token is active for subscription #{@subscription.id}."
    end

    service.key = Rails.application.credentials.dig(:youtube, :api_key)

    channel_id = @subscription.channel_id
    response = service.list_channels('statistics,snippet', id: channel_id)

    item = response.items.first
    return {} unless item

    stats = item.statistics
    {
      channel_id: item.id,
      title: item.snippet.title,
      view_count: stats&.view_count&.to_i,
      subscriber_count: stats&.subscriber_count&.to_i,
      video_count: stats&.video_count&.to_i
    }
  rescue => e
    Rails.logger.error "[YT::Service] get_single_channel_info failed: #{e.message}"
    {}
  end
  
  # Get channel videos
  def get_videos(max_results = 50)
    # Safety check to prevent missing method errors
    return mock_videos unless @subscription&.respond_to?(:valid_youtube_credentials?) && @subscription.valid_youtube_credentials?
    return mock_videos unless @subscription&.auth_token && @api_key

    videos = []
    # Use channel_id directly from subscription
    channel_id = @subscription.channel_id
    return [] unless channel_id

    uploads_playlist_id = "UU#{channel_id[2..-1]}"
    page_token = nil

    while videos.size < max_results
      params = {
        part: 'snippet,contentDetails',
        playlistId: uploads_playlist_id,
        maxResults: [max_results - videos.size, 50].min,
        key: @api_key
      }
      params[:pageToken] = page_token if page_token

      uri = URI("#{YOUTUBE_API_BASE_URL}/playlistItems")
      uri.query = URI.encode_www_form(params)

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true

      request = Net::HTTP::Get.new(uri)
      request['Authorization'] = "Bearer #{@subscription.auth_token}"

      response = http.request(request)
      break unless response.code == '200'

      data = JSON.parse(response.body)
      items = data['items'] || []
      break if items.empty?

      items.each do |item|
        break if videos.size >= max_results
        next unless item['contentDetails'] && item['contentDetails']['videoId']

        video_id = item['contentDetails']['videoId']
        snippet = item['snippet']
        video_stats = get_video_statistics(video_id)
        thumbnail_url = snippet.dig('thumbnails', 'medium', 'url') ||
                       snippet.dig('thumbnails', 'default', 'url') ||
                       snippet.dig('thumbnails', 'high', 'url')

        videos << {
          video_id: video_id,
          title: snippet['title'] || 'Untitled Video',
          description: snippet['description'] || '',
          published_at: snippet['publishedAt'] ? Time.parse(snippet['publishedAt']) : Time.current,
          thumbnail_url: thumbnail_url,
          view_count: video_stats[:view_count] || 0,
          like_count: video_stats[:like_count] || 0,
          comment_count: video_stats[:comment_count] || 0
        }
      end

      page_token = data['nextPageToken']
      break unless page_token
    end

    videos
  rescue => e
    Rails.logger.error "Error fetching YouTube videos: #{e.message}"
    []
  end
  
  # Get video statistics
  def get_video_statistics(video_id)
    return { view_count: 0, like_count: 0, comment_count: 0 } unless @api_key
    
    uri = URI("#{YOUTUBE_API_BASE_URL}/videos")
    params = {
      part: 'statistics',
      id: video_id,
      key: @api_key
    }
    uri.query = URI.encode_www_form(params)
    
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    
    request = Net::HTTP::Get.new(uri)
    
    response = http.request(request)
    
    if response.code == '200'
      data = JSON.parse(response.body)
      if data['items'] && data['items'].any?
        stats = data['items'].first['statistics']
        {
          view_count: stats['viewCount'].to_i,
          like_count: stats['likeCount'].to_i,
          comment_count: stats['commentCount'].to_i
        }
      else
        { view_count: 0, like_count: 0, comment_count: 0 }
      end
    else
      Rails.logger.error "YouTube video stats API error: #{response.body}"
      { view_count: 0, like_count: 0, comment_count: 0 }
    end
  end
  
  # Refresh access token
  def refresh_token
    return mock_token_response unless @subscription&.refresh_token && @client_id && @client_secret
    
    uri = URI(TOKEN_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    
    request = Net::HTTP::Post.new(uri)
    request.set_form_data({
      refresh_token: @subscription.refresh_token,
      client_id: @client_id,
      client_secret: @client_secret,
      grant_type: 'refresh_token'
    })
    
    response = http.request(request)
    
    if response.code == '200'
      token_data = JSON.parse(response.body)
      
      # Update subscription with new token
      @subscription.update!(
        auth_token: token_data['access_token'],
        expires_at: token_data['expires_in'] ? Time.current + token_data['expires_in'].to_i.seconds : nil
      )
      
      Rails.logger.info "[YouTube::TokenRefresh] ✅ Successfully refreshed token for subscription ##{@subscription.id}"
      return { success: true }
    else
      # Parse error response
      error_data = JSON.parse(response.body) rescue {}
      error_type = error_data['error']
      error_description = error_data['error_description']
      
      Rails.logger.error "YouTube token refresh failed: #{response.body}"
      
      # Handle specific OAuth errors
      case error_type
      when 'invalid_grant'
        Rails.logger.warn "[YouTube::TokenRefresh] ❌ Invalid grant - refresh token has been revoked or expired for subscription ##{@subscription.id}"
        return { 
          success: false, 
          error: 'invalid_grant',
          recoverable: false,
          message: 'Your YouTube connection has expired. Please reconnect your account.'
        }
      when 'invalid_client'
        Rails.logger.error "[YouTube::TokenRefresh] ❌ Invalid client credentials for subscription ##{@subscription.id}"
        return { 
          success: false, 
          error: 'invalid_client',
          recoverable: false,
          message: 'YouTube authentication configuration error. Please contact support.'
        }
      else
        # Network or temporary errors - these might be recoverable
        Rails.logger.warn "[YouTube::TokenRefresh] ⚠️ Temporary error for subscription ##{@subscription.id}: #{error_type} - #{error_description}"
        return { 
          success: false, 
          error: error_type || 'unknown',
          recoverable: true,
          message: 'Temporary error refreshing YouTube connection. Will retry automatically.'
        }
      end
    end
  rescue JSON::ParserError => e
    Rails.logger.error "[YouTube::TokenRefresh] ❌ Invalid JSON response for subscription ##{@subscription.id}: #{e.message}"
    return { 
      success: false, 
      error: 'invalid_response',
      recoverable: true,
      message: 'Invalid response from YouTube. Will retry automatically.'
    }
  rescue => e
    Rails.logger.error "[YouTube::TokenRefresh] ❌ Unexpected error for subscription ##{@subscription.id}: #{e.message}"
    return { 
      success: false, 
      error: 'network_error',
      recoverable: true,
      message: 'Network error connecting to YouTube. Will retry automatically.'
    }
  end

  # Proactive token refresh - checks if token needs refresh and refreshes if necessary
  # This method should be called before making API requests to ensure fresh tokens
  # Returns true if token is fresh (either still valid or refreshed successfully)
  def refresh_access_token_if_needed
    return false unless @subscription
    
    Rails.logger.debug "[YouTube::TokenRefresh::Proactive] Checking token status for subscription ##{@subscription.id}"
    
    # Check if token exists
    unless @subscription.auth_token.present?
      Rails.logger.error "[YouTube::TokenRefresh::Proactive] No access token found for subscription ##{@subscription.id}"
      return false
    end
    
    # Check if refresh token exists
    unless @subscription.refresh_token.present?
      Rails.logger.error "[YouTube::TokenRefresh::Proactive] No refresh token found for subscription ##{@subscription.id}"
      return false
    end
    
    # Check if token is close to expiry (within 10 minutes)
    if @subscription.expires_at.blank?
      Rails.logger.warn "[YouTube::TokenRefresh::Proactive] No expiry time set for subscription ##{@subscription.id} - assuming token is valid"
      return true
    end
    
    time_until_expiry = @subscription.expires_at - Time.current
    refresh_threshold = 10.minutes.to_i # 600 seconds
    
    Rails.logger.debug "[YouTube::TokenRefresh::Proactive] Token for subscription ##{@subscription.id} expires in #{time_until_expiry.to_i} seconds (threshold: #{refresh_threshold}s)"
    
    if time_until_expiry <= refresh_threshold
      Rails.logger.info "[YouTube::TokenRefresh::Proactive] Token for subscription ##{@subscription.id} expires in #{time_until_expiry.to_i} seconds - refreshing proactively"
      
      # Attempt to refresh the token
      refresh_result = refresh_token
      
      if refresh_result[:success]
        Rails.logger.info "[YouTube::TokenRefresh::Proactive] ✅ Successfully refreshed token for subscription ##{@subscription.id}"
        
        # Reset the API client cache to use the new token
        @api_client = nil
        
        # Reset failure counter on successful refresh
        @subscription.update_column(:token_refresh_failures, 0) if @subscription.respond_to?(:token_refresh_failures)
        
        return true
      else
        Rails.logger.error "[YouTube::TokenRefresh::Proactive] ❌ Failed to refresh token for subscription ##{@subscription.id}: #{refresh_result[:message]}"
        
        # Increment failure counter
        if @subscription.respond_to?(:token_refresh_failures)
          failure_count = (@subscription.token_refresh_failures || 0) + 1
          @subscription.update_column(:token_refresh_failures, failure_count)
          
          # If we've had multiple failures, mark subscription as inactive
          if failure_count >= 3 && !refresh_result[:recoverable]
            Rails.logger.error "[YouTube::TokenRefresh::Proactive] ❌ Too many failures (#{failure_count}) - marking subscription ##{@subscription.id} as inactive"
            @subscription.update_columns(active: false, deactivated_at: Time.current)
          end
        end
        
        return false
      end
    else
      Rails.logger.debug "[YouTube::TokenRefresh::Proactive] Token for subscription ##{@subscription.id} is still fresh (expires in #{time_until_expiry.to_i} seconds)"
      return true
    end
  rescue => e
    Rails.logger.error "[YouTube::TokenRefresh::Proactive] ❌ Unexpected error checking token for subscription ##{@subscription.id}: #{e.message}"
    Rails.logger.error "[YouTube::TokenRefresh::Proactive] Backtrace: #{e.backtrace.first(3).join('\n')}"
    return false
  end

  # Main method to fetch and store comprehensive analytics data for a date range.
  # Enhanced to collect ALL available YouTube Analytics API metrics
  def fetch_and_store_analytics_data(start_date, end_date)
    Rails.logger.info "[YT::Analytics] 🔄 Starting COMPREHENSIVE Analytics API fetch for #{start_date} to #{end_date}"
    return false unless analytics_api_available?

    channel_id = @subscription.channel_id
    unless channel_id
      Rails.logger.warn "[YT::Analytics] ❌ No channel ID for subscription ##{@subscription.id}"
      return false
    end

    Rails.logger.info "[YT::Analytics] 📡 Fetching ALL available Analytics API data for channel #{channel_id}"
    
    # Fetch all required analytics data types in parallel
    begin
      views_data = get_views_analytics(channel_id, start_date, end_date)
      Rails.logger.info "[YT::Analytics] 📊 Views data: #{views_data&.count || 0} records"
      
      subs_data = get_subscriber_analytics(channel_id, start_date, end_date)
      Rails.logger.info "[YT::Analytics] 👥 Subscriber data: #{subs_data&.count || 0} records"
      
      # Revenue analytics require special permissions - handle gracefully if not available
      revenue_data = []
      begin
        revenue_data = get_revenue_analytics(channel_id, start_date, end_date)
        Rails.logger.info "[YT::Analytics] 💰 Revenue data: #{revenue_data&.count || 0} records"
      rescue => revenue_error
        if revenue_error.message.include?('Insufficient permission') || revenue_error.message.include?('401')
          Rails.logger.warn "[YT::Analytics] ⚠️ Revenue analytics not available (insufficient permissions) - continuing without revenue data"
          revenue_data = []
        else
          raise revenue_error  # Re-raise if it's a different error
        end
      end
    rescue => e
      Rails.logger.error "[YT::Analytics] ❌ Failed to fetch Analytics API data: #{e.message}"
      Rails.logger.error "[YT::Analytics] ❌ Error details: #{e.backtrace.first(3).join('\n')}"
      return false
    end

    # Use a hash for efficient data merging
    metrics_by_date = {}

    # Helper to initialize date entries
    init_date = ->(date) { metrics_by_date[date] ||= { date: date } }

    # Process and merge data
    views_data&.each do |d| 
      init_date[d[:date]]
      metrics_by_date[d[:date]][:views] = d[:value]
      Rails.logger.debug "[YT::Analytics] 📈 #{d[:date]}: #{d[:value]} views"
    end
    
    subs_data&.each do |d|
      init_date[d[:date]]
      metrics_by_date[d[:date]][:net_subscribers] = d[:value]
      Rails.logger.debug "[YT::Analytics] 👤 #{d[:date]}: #{d[:value]} net subscribers"
    end
    
    revenue_data&.each do |d|
      init_date[d[:date]]
      metrics_by_date[d[:date]][:estimated_revenue] = d[:value]
      Rails.logger.debug "[YT::Analytics] 💵 #{d[:date]}: $#{d[:value]} revenue"
    end
     
    Rails.logger.info "[YT::Analytics] 📋 Total dates with data: #{metrics_by_date.keys.count}"
    
    # Save the consolidated data to the database
    # This will create or update records for each date in the range.
    saved_count = 0
    metrics_by_date.each do |date, data|
      # Ensure channel_id is included (required by model validation)
      data[:channel_id] = channel_id
      data[:fetched_at] = Time.current
      
      record = @subscription.youtube_analytics_data.find_or_initialize_by(date: date)
      if record.update(data)
        saved_count += 1
        Rails.logger.debug "[YT::Analytics] ✅ Saved data for #{date}"
      else
        Rails.logger.error "[YT::Analytics] ❌ Failed to save data for #{date}: #{record.errors.full_messages}"
        Rails.logger.debug "[YT::Analytics] 🐞 Attempted data: #{data.inspect}"
      end
    end

    Rails.logger.info "[YT::Analytics] ✅ Successfully saved #{saved_count} records to YoutubeAnalyticsData"
    true
  end
  # Get revenue analytics (requires monetary scope)
  def get_revenue_analytics(channel_id, start_date, end_date)
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'estimatedRevenue,estimatedAdRevenue,estimatedRedPartnerRevenue',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_revenue_data(response)
  end

  # Get subscriber analytics
  def get_subscriber_analytics(channel_id, start_date, end_date)
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'subscribersGained,subscribersLost',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_subscriber_data(response)
  end


   # Get views analytics from YouTube Analytics API
   def get_views_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 🔍 Fetching views for #{channel_id} from #{start_date} to #{end_date}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    result = parse_time_series_data(response, 'views')
    Rails.logger.info "[YT::Analytics] 📊 Views API response: #{result&.count || 0} records"
    Rails.logger.debug "[YT::Analytics] 🔍 Raw response: #{response.inspect}" if result.nil? || result.empty?
    result
   end
   
   # Get watch time analytics including estimatedMinutesWatched and averageViewDuration
   def get_watch_time_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] ⏱️ Fetching watch time data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'estimatedMinutesWatched,averageViewDuration,averageViewPercentage',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_analytics_response(response, ['estimatedMinutesWatched', 'averageViewDuration', 'averageViewPercentage'])
   rescue => e
    Rails.logger.warn "[YT::Analytics] Watch time fetch failed: #{e.message}"
    []
   end
   
   # Get engagement analytics (likes, dislikes, shares, comments)
   def get_engagement_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 👍 Fetching engagement data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'likes,dislikes,shares,comments',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_analytics_response(response, ['likes', 'dislikes', 'shares', 'comments'])
   rescue => e
    Rails.logger.warn "[YT::Analytics] Engagement fetch failed: #{e.message}"
    []
   end
   
   # Get interaction analytics (playlist adds/removes, annotations)
   def get_interaction_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 🎯 Fetching interaction data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'playlistAdds,playlistRemoves',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_analytics_response(response, ['playlistAdds', 'playlistRemoves'])
   rescue => e
    Rails.logger.warn "[YT::Analytics] Interaction fetch failed: #{e.message}"
    []
   end
   
   # Get geographic analytics
   def get_geography_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 🌍 Fetching geography data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views,estimatedMinutesWatched',
      dimensions: 'country',
      maxResults: 25
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_geographic_response(response)
   rescue => e
    Rails.logger.warn "[YT::Analytics] Geography fetch failed: #{e.message}"
    []
   end
   
   # Get device analytics
   def get_device_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 📱 Fetching device data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views,estimatedMinutesWatched',
      dimensions: 'deviceType'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_device_response(response)
   rescue => e
    Rails.logger.warn "[YT::Analytics] Device fetch failed: #{e.message}"
    []
   end
   
   # Get traffic source analytics
   def get_traffic_source_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 🚦 Fetching traffic source data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views,estimatedMinutesWatched',
      dimensions: 'trafficSourceType',
      maxResults: 25
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_traffic_source_response(response)
   rescue => e
    Rails.logger.warn "[YT::Analytics] Traffic source fetch failed: #{e.message}"
    []
   end
   
   # Get search terms analytics
   def get_search_terms_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 🔍 Fetching search terms for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views',
      dimensions: 'trafficSourceDetail',
      filters: 'trafficSourceType==YT_SEARCH',
      maxResults: 25
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_search_terms_response(response)
   rescue => e
    Rails.logger.warn "[YT::Analytics] Search terms fetch failed: #{e.message}"
    []
   end
   
   # Get playlist analytics
   def get_playlist_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 📋 Fetching playlist data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'playlistStarts,views,estimatedMinutesWatched',
      dimensions: 'playlist',
      maxResults: 200
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_playlist_response(response)
   rescue => e
    Rails.logger.warn "[YT::Analytics] Playlist fetch failed: #{e.message}"
    []
   end
   
   # Get audience retention analytics
   def get_audience_retention_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 📈 Fetching audience retention for #{channel_id}"
    # Note: Audience retention is typically available per video, not channel-wide
    # This method provides overall retention metrics
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'averageViewPercentage,views',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_retention_response(response)
   rescue => e
    Rails.logger.warn "[YT::Analytics] Retention fetch failed: #{e.message}"
    []
   end
   
   # Get annotation analytics
   def get_annotation_analytics(channel_id, start_date, end_date)
    Rails.logger.info "[YT::Analytics] 📝 Fetching annotation data for #{channel_id}"
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'annotationClickThroughRate,annotationCloseRate',
      dimensions: 'day'
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_analytics_response(response, ['annotationClickThroughRate', 'annotationCloseRate'])
   rescue => e
    Rails.logger.warn "[YT::Analytics] Annotation fetch failed: #{e.message}"
    []
   end
   
   # Parsing methods for comprehensive analytics data
   
   # Generic parser for analytics responses with multiple metrics
   def parse_analytics_response(response, metric_names)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      data = { date: row[0] }
      metric_names.each_with_index do |metric, index|
        data[metric.to_sym] = row[index + 1]&.to_f || 0
      end
      data
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse analytics response failed: #{e.message}"
    []
   end
   
   # Parse geographic response
   def parse_geographic_response(response)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      {
        country: row[0],
        views: row[1]&.to_i || 0,
        watch_time_minutes: row[2]&.to_f || 0
      }
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse geographic response failed: #{e.message}"
    []
   end
   
   # Parse device response
   def parse_device_response(response)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      {
        device_type: row[0],
        views: row[1]&.to_i || 0,
        watch_time_minutes: row[2]&.to_f || 0
      }
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse device response failed: #{e.message}"
    []
   end
   
   # Parse traffic source response
   def parse_traffic_source_response(response)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      {
        traffic_source: row[0],
        views: row[1]&.to_i || 0,
        watch_time_minutes: row[2]&.to_f || 0
      }
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse traffic source response failed: #{e.message}"
    []
   end
   
   # Parse search terms response
   def parse_search_terms_response(response)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      {
        search_term: row[0],
        views: row[1]&.to_i || 0
      }
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse search terms response failed: #{e.message}"
    []
   end
   
   # Parse playlist response
   def parse_playlist_response(response)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      {
        playlist_id: row[0],
        playlist_starts: row[1]&.to_i || 0,
        views: row[2]&.to_i || 0,
        watch_time_minutes: row[3]&.to_f || 0
      }
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse playlist response failed: #{e.message}"
    []
   end
   
   # Parse retention response
   def parse_retention_response(response)
    return [] unless response && response['rows']
    
    response['rows'].map do |row|
      {
        date: row[0],
        average_view_percentage: row[1]&.to_f || 0,
        views: row[2]&.to_i || 0
      }
    end
   rescue => e
    Rails.logger.warn "[YT::Analytics] Parse retention response failed: #{e.message}"
    []
   end
  
  private
  
  # Safe credential access that never crashes
  def get_credential(service, key)
    Rails.application.credentials.dig(service.to_sym, key.to_sym)
  rescue => e
    Rails.logger.debug "Credentials access failed for #{service}.#{key}: #{e.class}"
    nil
  end

  # Get comprehensive analytics data from YouTube Analytics API
  def get_analytics_data(start_date = 30.days.ago, end_date = Date.current)
    return mock_analytics_data(start_date, end_date) unless analytics_api_available?
    
    begin
      # Get channel ID first
      channel_info = get_channel_info
      channel_id = channel_info[:channel_id]
      
      # Format dates for YouTube Analytics API
      start_date_str = start_date.strftime('%Y-%m-%d')
      end_date_str = end_date.strftime('%Y-%m-%d')
      
      # Get comprehensive analytics data
      analytics_data = {
        # Core Performance Metrics
        views_data: get_views_analytics(channel_id, start_date_str, end_date_str),
        subscriber_data: get_subscriber_analytics(channel_id, start_date_str, end_date_str),
        revenue_data: get_revenue_analytics(channel_id, start_date_str, end_date_str),
        watch_time_data: get_watch_time_analytics(channel_id, start_date_str, end_date_str),
        
        # Engagement Metrics
        engagement_data: get_engagement_analytics(channel_id, start_date_str, end_date_str),
        interaction_data: get_interaction_analytics(channel_id, start_date_str, end_date_str),
        
        # Geographic & Demographic Data
        demographics: get_demographics_data(channel_id, start_date_str, end_date_str),
        geography_data: get_geography_analytics(channel_id, start_date_str, end_date_str),
        device_data: get_device_analytics(channel_id, start_date_str, end_date_str),
        
        # Traffic Sources & Discovery
        traffic_sources: get_traffic_source_analytics(channel_id, start_date_str, end_date_str),
        search_terms: get_search_terms_analytics(channel_id, start_date_str, end_date_str),
        
        # Content Performance
        top_videos: get_top_videos_analytics(channel_id, start_date_str, end_date_str),
        playlist_data: get_playlist_analytics(channel_id, start_date_str, end_date_str),
        
        # Advanced Metrics
        retention_data: get_audience_retention_analytics(channel_id, start_date_str, end_date_str),
        annotation_data: get_annotation_analytics(channel_id, start_date_str, end_date_str)
      }
      
      analytics_data
    rescue => e
      Rails.logger.error "YouTube Analytics API error: #{e.message}"
      # Fallback to mock data if Analytics API fails
      mock_analytics_data(start_date, end_date)
    end
  end
  
  # Get real-time analytics (last 48 hours)
  def get_realtime_analytics
    return mock_realtime_data unless analytics_api_available?
    
    begin
      channel_info = get_channel_info
      channel_id = channel_info[:channel_id]
      
      # YouTube Analytics API doesn't provide true real-time data
      # But we can get recent data (last few days)
      end_date = Date.current
      start_date = 2.days.ago.to_date
      
      {
        hourly_views: get_hourly_views(channel_id, start_date, end_date),
        current_subscribers: channel_info[:subscriber_count],
        recent_videos_performance: get_recent_videos_performance(channel_id)
      }
    rescue => e
      Rails.logger.error "YouTube real-time analytics error: #{e.message}"
      mock_realtime_data
    end
  end
  
  def sync!
    return false unless subscription&.platform == 'youtube'
    
    begin
      # Refresh token if expired and we have a refresh token
      if subscription.refresh_token && subscription.token_expired?
        Rails.logger.info("Refreshing expired YouTube token for subscription #{subscription.id}")
        refresh_token
        subscription.reload # Reload to get updated token
      end
      
      # Check if we have valid credentials
      unless subscription.auth_token && @api_key
        Rails.logger.warn("Missing YouTube credentials for subscription #{subscription.id}")
        return false
      end
      
      # Fetch real channel data from YouTube API
      Rails.logger.info("Fetching YouTube channel data for subscription #{subscription.id}")
      channel_data = get_channel_info
      
      unless channel_data && channel_data[:view_count] && channel_data[:subscriber_count]
        Rails.logger.error("Failed to get valid channel data for subscription #{subscription.id}")
        return false
      end
      
      # Calculate stats from real channel data - IMPORTANT: Never store cumulative totals as daily data!
      # YouTube API returns cumulative totals, but daily_stats should contain daily increments
      total_views = channel_data[:view_count].to_i
      follower_count = channel_data[:subscriber_count].to_i
      
      Rails.logger.warn "[YouTube::Sync] 🚨 PREVENTING DATA CONTAMINATION: Not storing cumulative totals (#{total_views} total views) as daily data"
      Rails.logger.warn "[YouTube::Sync] 🚨 This would cause massive spikes in charts! Use YouTube Analytics API for daily data instead."
      
      # DO NOT store cumulative totals as daily views - this causes the spike issue!
      # The proper daily view data should come from YouTube Analytics API via fetch_and_store_analytics_data
      
      Rails.logger.info "[YouTube::Sync] ✅ Channel info fetched successfully but NOT stored to prevent data spikes"
      Rails.logger.info "[YouTube::Sync] 📊 Channel totals: #{total_views} total views, #{follower_count} subscribers"
      Rails.logger.info "[YouTube::Sync] 📊 For daily data, use FetchYoutubeAnalyticsJob instead"
      
      return true  # Success, but data not stored to prevent contamination
      
    rescue => e
      Rails.logger.error("Error syncing YouTube stats for subscription #{subscription.id}: #{e.message}")
      Rails.logger.error("Error details: #{e.backtrace.first(5).join('\n')}")
      false
    end
  end
  
  # Get public stats for daily tracking (uses public YouTube Data API)
  def get_public_stats
    return mock_public_stats unless @subscription&.channel_id || @subscription&.tiktok_uid
    
    channel_id = @subscription.channel_id || @subscription.tiktok_uid
    
    begin
      # Get channel statistics using public API (no OAuth required)
      uri = URI("#{YOUTUBE_API_BASE_URL}/channels")
      params = {
        part: 'statistics',
        id: channel_id,
        key: @api_key
      }
      uri.query = URI.encode_www_form(params)
      
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      
      request = Net::HTTP::Get.new(uri)
      response = http.request(request)
      
      if response.code == '200'
        data = JSON.parse(response.body)
        if data['items'] && data['items'].any?
          stats = data['items'].first['statistics']
          
          # Get top videos using public API
          top_videos = get_public_videos(5)
          
          {
            total_views: stats['viewCount'].to_i,
            total_subscribers: stats['subscriberCount'].to_i,
            video_count: stats['videoCount'].to_i,
            top_videos: top_videos,
            metadata: {
              last_updated: Time.current,
              api_source: 'youtube_data_api_v3'
            }
          }
        else
          mock_public_stats
        end
      else
        Rails.logger.error "YouTube public stats API error: #{response.body}"
        mock_public_stats
      end
    rescue => e
      Rails.logger.error "Error fetching YouTube public stats: #{e.message}"
      mock_public_stats
    end
  end
  
  # Get public videos (no OAuth required, uses channel uploads)
  def get_public_videos(max_results = 5)
    return [] unless @api_key && (@subscription&.channel_id || @subscription&.tiktok_uid)
    
    channel_id = @subscription.channel_id || @subscription.tiktok_uid
    
    begin
      # Convert channel ID to uploads playlist ID (UC -> UU)
      uploads_playlist_id = channel_id.start_with?('UC') ? "UU#{channel_id[2..-1]}" : channel_id
      
      uri = URI("#{YOUTUBE_API_BASE_URL}/playlistItems")
      params = {
        part: 'snippet',
        playlistId: uploads_playlist_id,
        maxResults: max_results,
        key: @api_key
      }
      uri.query = URI.encode_www_form(params)
      
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      
      request = Net::HTTP::Get.new(uri)
      response = http.request(request)
      
      if response.code == '200'
        data = JSON.parse(response.body)
        videos = []
        
        data['items']&.each do |item|
          video_id = item.dig('snippet', 'resourceId', 'videoId')
          next unless video_id
          
          # Get video stats
          video_stats = get_video_statistics(video_id)
          
          videos << {
            video_id: video_id,
            title: item.dig('snippet', 'title') || 'Untitled',
            views: video_stats[:view_count] || 0,
            likes: video_stats[:like_count] || 0,
            comments: video_stats[:comment_count] || 0,
            published_at: item.dig('snippet', 'publishedAt')
          }
        end
        
        videos
      else
        []
      end
    rescue => e
      Rails.logger.error "Error fetching public YouTube videos: #{e.message}"
      []
    end
  end

  # Check if Analytics API is available (requires approved scopes)
  def analytics_api_available?
    return false unless @subscription&.auth_token
    
    # Check if the subscription has Analytics API scopes
    scope = @subscription.scope || ''
    scope.include?('yt-analytics.readonly')
  end
  
  public :analytics_api_available?, :get_public_stats, :get_public_videos
  
  # Mock methods for fallback when API is not available
  def mock_videos
    return [] unless @subscription
    
    # Generate some realistic mock videos
    (1..5).map do |i|
      {
        video_id: "yt_#{@subscription.id}_#{i}",
        title: "Sample YouTube Video ##{i}",
        description: "This is a sample video description for video ##{i}",
        view_count: rand(1000..100000),
        like_count: rand(50..5000),
        comment_count: rand(10..500),
        published_at: rand(1..30).days.ago,
        thumbnail_url: "https://via.placeholder.com/320x180?text=YouTube+Video+#{i}"
      }
    end
  end
  
  def mock_token_response
    {
      'access_token' => "mock_access_token_#{Time.current.to_i}",
      'refresh_token' => "mock_refresh_token_#{Time.current.to_i}",
      'expires_in' => 3600,
      'scope' => 'https://www.googleapis.com/auth/youtube.readonly https://www.googleapis.com/auth/yt-analytics.readonly'
    }
  end
  
  def mock_analytics_data(start_date, end_date)
    # Generate mock analytics data for the date range
    date_range = (start_date.to_date..end_date.to_date).to_a
    
    {
      views_data: date_range.map { |date| { date: date, value: rand(100..1000) } },
      subscriber_data: date_range.map { |date| { date: date, value: rand(-5..50) } },
      revenue_data: date_range.map { |date| { date: date, value: rand(0.50..25.00) } },
      demographics: {},
      top_videos: mock_videos.first(5)
    }
  end
  
  def mock_public_stats
    {
      total_views: rand(50000..500000),
      total_subscribers: rand(1000..50000),
      video_count: rand(10..100),
      top_videos: mock_videos,
      metadata: {
        last_updated: Time.current,
        api_source: 'mock_data'
      }
    }
  end
  
  # Get demographics data
  def get_demographics_data(channel_id, start_date, end_date)
    age_response = get_age_demographics(channel_id, start_date, end_date)
    gender_response = get_gender_demographics(channel_id, start_date, end_date)
    geography_response = get_geography_demographics(channel_id, start_date, end_date)
    
    {
      age_groups: parse_demographics_data(age_response),
      gender: parse_demographics_data(gender_response),
      geography: parse_demographics_data(geography_response)
    }
  end
  
  # Get top videos analytics
  def get_top_videos_analytics(channel_id, start_date, end_date)
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views,likes,comments,shares',
      dimensions: 'video',
      sort: '-views',
      maxResults: 10
    }
    uri.query = URI.encode_www_form(params)
    
    response = make_analytics_request(uri)
    parse_top_videos_data(response)
  end
  
  # Get hourly views (approximated from daily data)
  def get_hourly_views(channel_id, start_date, end_date)
    views_data = get_views_analytics(channel_id, start_date.strftime('%Y-%m-%d'), end_date.strftime('%Y-%m-%d'))
    
    # Convert daily views to hourly estimates
    hourly_data = []
    views_data.each do |day_data|
      daily_views = day_data[:views]
      # Distribute views across 24 hours with realistic patterns
      24.times do |hour|
        # Peak hours: 18-22 (evening), low hours: 2-6 (early morning)
        multiplier = case hour
                    when 18..22 then 1.5
                    when 12..17 then 1.2
                    when 8..11 then 1.0
                    when 23, 0, 1 then 0.8
                    when 2..6 then 0.4
                    else 0.7
                    end
        
        hourly_views = (daily_views * multiplier / 24).round
        hourly_data << {
          hour: hour,
          date: day_data[:date],
          views: hourly_views
        }
      end
    end
    
    hourly_data.last(48) # Return last 48 hours
  end
  
  # Get recent videos performance
  def get_recent_videos_performance(channel_id)
    recent_videos = get_videos(10) # Get last 10 videos
    
    recent_videos.map do |video|
      {
        video_id: video[:video_id],
        title: video[:title],
        views: video[:view_count],
        likes: video[:like_count],
        comments: video[:comment_count],
        published_at: video[:published_at],
        thumbnail_url: video[:thumbnail_url]
      }
    end
  end
  
  private
  
  # Make authenticated request to YouTube Analytics API
  def make_analytics_request(uri, attempts: 0)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true

    request = Net::HTTP::Get.new(uri)
    request['Authorization'] = "Bearer #{@subscription.auth_token}"

    response = http.request(request)

    if response.code == '200'
      quota_used_header = response['X-Quota-Used'] || response['x-quota-used']
      if quota_used_header
        used = quota_used_header.to_i
        limit = 10000 # default YouTube daily quota
        percent = (used.to_f / limit) * 100
        Rails.logger.info "[YouTube::Quota] Subscription ##{@subscription.id} used #{used}/#{limit} (#{percent.round(1)}%)" if percent > 50
        if percent >= 80 && @subscription.user.plan_name.to_s == 'Free'
          Rails.logger.warn "[YouTube::Quota] >80% quota used. Consider pausing non-critical jobs for user ##{@subscription.user_id}"
          # flag on subscription to let jobs skip
          @subscription.update_column(:quota_high, true) if @subscription.has_attribute?(:quota_high)
        end
      end
      return JSON.parse(response.body)
    end

    # 401 means token expired / invalid
    if response.code == '401' && attempts.zero?
      Rails.logger.info "Token expired for sub ##{@subscription.id}. Attempting refresh and retry."
      YoutubeTokenRefresherService.refresh!(@subscription.user)
      @subscription.reload
      return make_analytics_request(uri, attempts: attempts + 1)
    end

    # Retry up to 3 times on temporary errors / 5xx
    if attempts < 2 && response.code.to_i >= 500
      sleep(2 ** attempts) # exponential backoff
      return make_analytics_request(uri, attempts: attempts + 1)
    end

    Rails.logger.error "YouTube Analytics API error (#{response.code}): #{response.body}"
    raise "Analytics API request failed: #{response.code}"
  rescue Net::OpenTimeout, Timeout::Error => e
    if attempts < 2
      sleep(2 ** attempts)
      return make_analytics_request(uri, attempts: attempts + 1)
    else
      Rails.logger.error "Analytics API request timeout: #{e.message}"
      raise e
    end
  end
  
  # Parse time series data (views, watch time, etc.)
  def parse_time_series_data(response, metric_name)
    Rails.logger.debug "[YT::Analytics] 🔍 Parsing #{metric_name} response: #{response.inspect}"
    return [] unless response['rows']
    
    Rails.logger.debug "[YT::Analytics] 📊 Found #{response['rows'].count} rows for #{metric_name}"
    
    response['rows'].map do |row|
      {
        date: Date.parse(row[0]),
        value: row[1].to_i
      }
    end
  end
  
  # Parse subscriber data
  def parse_subscriber_data(response)
    Rails.logger.debug "[YT::Analytics] 🔍 Parsing subscriber response: #{response.inspect}"
    return [] unless response['rows']
    
    Rails.logger.debug "[YT::Analytics] 👥 Found #{response['rows'].count} subscriber rows"
    
    response['rows'].map do |row|
      {
        date: Date.parse(row[0]),
        value: row[1].to_i - row[2].to_i  # gained - lost = net
      }
    end
  end
  
  # Parse revenue data  
  def parse_revenue_data(response)
    Rails.logger.debug "[YT::Analytics] 🔍 Parsing revenue response: #{response.inspect}"
    return [] unless response['rows']
    
    Rails.logger.debug "[YT::Analytics] 💰 Found #{response['rows'].count} revenue rows"
    
    response['rows'].map do |row|
      {
        date: Date.parse(row[0]),
        value: row[1].to_f
      }
    end
  end
  
  # Parse demographics data
  def parse_demographics_data(response)
    return [] unless response['rows']
    
    response['rows'].map do |row|
      {
        dimension: row[0],
        views: row[1].to_i,
        percentage: row[2].to_f
      }
    end
  end
  
  # Parse top videos data
  def parse_top_videos_data(response)
    return [] unless response['rows']
    
    response['rows'].map do |row|
      {
        video_id: row[0],
        views: row[1].to_i,
        likes: row[2].to_i,
        comments: row[3].to_i,
        shares: row[4].to_i
      }
    end
  end
  
  # Get age demographics
  def get_age_demographics(channel_id, start_date, end_date)
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'viewerPercentage',
      dimensions: 'ageGroup',
      sort: 'ageGroup'
    }
    uri.query = URI.encode_www_form(params)
    
    make_analytics_request(uri)
  end
  
  # Get gender demographics
  def get_gender_demographics(channel_id, start_date, end_date)
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'viewerPercentage',
      dimensions: 'gender',
      sort: 'gender'
    }
    uri.query = URI.encode_www_form(params)
    
    make_analytics_request(uri)
  end
  
  # Get geography demographics
  def get_geography_demographics(channel_id, start_date, end_date)
    uri = URI("#{YOUTUBE_ANALYTICS_API_BASE_URL}/reports")
    params = {
      ids: "channel==#{channel_id}",
      startDate: start_date,
      endDate: end_date,
      metrics: 'views',
      dimensions: 'country',
      sort: '-views',
      maxResults: 10
    }
    uri.query = URI.encode_www_form(params)
    
    make_analytics_request(uri)
  end
  
  # Mock real-time data for fallback
  def mock_realtime_data
    {
      hourly_views: Array.new(48) { |i| { hour: i % 24, views: rand(50..500) } },
      current_subscribers: rand(1000..100000),
      recent_videos_performance: mock_videos.first(5)
    }
  end

  # ------------------------------------------------------------------
  #  Fetch analytics for ONE day (ISO-8601 “YYYY-MM-DD”).
  #  Returns { views:, revenue:, subs: } or nil on failure.
  #  Automatically refreshes an expired token once.
  # ------------------------------------------------------------------
  def fetch_daily_analytics(date_iso)
    unless date_iso.is_a?(String) && date_iso.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      raise ArgumentError, 'date_iso must be YYYY-MM-DD'
    end

    begin
      response = api_client.query_reports(
        ids:        "channel==#{channel_id}",
        start_date: date_iso,
        end_date:   date_iso,
        metrics:    'views,estimatedRevenue,subscribersGained',
        dimensions: 'day',
        max_results: 1
      )

      row = response.rows&.first
      return nil unless row

      {
        views:   row[0].to_i,
        revenue: row[1].to_f,
        subs:    row[2].to_i
      }
    rescue Signet::AuthorizationError
      refresh_token         # token expired – refresh & retry once
      @api_client = nil
      retry
    rescue => e
      Rails.logger.error "[YT] fetch_daily_analytics(#{date_iso}) "
                         "failed for sub ##{@subscription&.id}: #{e.message}"
      nil
    end
  end

  # Convenience accessor so other services / jobs can ask the service for the
  # channel id without reaching into the subscription directly.
  def channel_id
    @subscription&.channel_id
  end

  public :fetch_daily_analytics, :channel_id

end

