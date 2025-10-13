require 'timeout'

class SubscriptionsController < ApplicationController
  include OauthSyncSession
  
  before_action :authenticate_user!
  before_action :set_subscription, only: [:destroy]
  
  # Idempotent: if this filter is added twice, the method will short-circuit
  # when it sees orchestrated=1 or an existing sync_session_id in the redirect URL.
  after_action :append_sync_session_to_oauth_redirect, only: [:youtube_callback]
  
  def index
    @subscriptions = current_user.subscriptions.active.order(:platform, :account_name)
  rescue => e
    Rails.logger.error "Error in subscriptions#index: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    @subscriptions = []
    flash.now[:alert] = "There was an error loading your subscriptions. Please try refreshing the page."
  end

  def simple_index
    @subscriptions = current_user.subscriptions.active
    render :simple_index
  end

  def new
    @subscription = current_user.subscriptions.new
    
    # In a real app, this would redirect to OAuth providers
    # For now, we'll just show a mock form
  end

  def create
    # Handle both regular form submissions and OAuth callbacks
    if params[:subscription].present?
      # Regular form submission
      attrs = subscription_params
      attrs[:platform] ||= params[:platform] if params[:platform].present?
      @subscription = current_user.subscriptions.new(attrs)
      
      if @subscription.save
        # Start the background job to fetch data based on platform
        case @subscription.platform
        # TikTok support removed
        when 'youtube'
          FetchYoutubeAnalyticsJob.perform_async(@subscription.id)
        end
        
        redirect_to dashboard_path, notice: "#{@subscription.platform.capitalize} account successfully connected."
      else
        render :new, status: :unprocessable_entity
      end
    else
      # OAuth callback - TikTok support removed, only YouTube supported
      youtube_oauth_start
    end
  end
  
  def youtube_oauth_start
    # Start YouTube OAuth flow - redirect to Google
    begin
      # Check if Analytics API is requested (default to true for better UX)
      analytics_enabled = params[:analytics] != 'false'
      
      # Log OAuth start
      YoutubeConnectionLogger.log_oauth_start(current_user.id, analytics_enabled: analytics_enabled)
      
      # Enhanced environment validation
      unless ENV['YOUTUBE_CLIENT_ID'].present? && ENV['YOUTUBE_CLIENT_SECRET'].present?
        Rails.logger.error "[YouTube::OAuth::Start] Missing required environment variables"
        redirect_to subscriptions_path, alert: "YouTube integration is not properly configured. Please contact support."
        return
      end
      
      # Validate redirect URI format
      redirect_uri = request.base_url + auth_youtube_callback_path
      unless redirect_uri.start_with?('https://') || Rails.env.development?
        Rails.logger.error "[YouTube::OAuth::Start] Invalid redirect URI: #{redirect_uri}"
        redirect_to subscriptions_path, alert: "Invalid redirect configuration. Please contact support."
        return
      end
      
      # Initialize service with timeout protection
      youtube_service = YoutubeService.new
      
      # Generate OAuth URL with enhanced error handling
      oauth_url = youtube_service.oauth_url(redirect_uri, analytics_enabled)
      
      # Validate generated URL
      unless oauth_url.present? && oauth_url.start_with?('https://accounts.google.com/')
        Rails.logger.error "[YouTube::OAuth::Start] Invalid OAuth URL generated: #{oauth_url}"
        redirect_to subscriptions_path, alert: "Failed to generate authentication URL. Please try again."
        return
      end
      
      Rails.logger.info "[YouTube::OAuth::Start] Redirecting to Google OAuth: #{oauth_url[0..100]}..."
      redirect_to oauth_url, allow_other_host: true
      
    rescue Timeout::Error => e
      Rails.logger.error "[YouTube::OAuth::Start] Timeout error: #{e.message}"
      redirect_to subscriptions_path, alert: "Connection timeout. Please check your internet connection and try again."
    rescue => e
      Rails.logger.error "[YouTube::OAuth::Start] Unexpected error: #{e.class.name} - #{e.message}"
      Rails.logger.error "[YouTube::OAuth::Start] Backtrace: #{e.backtrace.first(10).join('\n')}"
      redirect_to subscriptions_path, alert: "Failed to start YouTube authentication. Please try again or contact support if the problem persists."
    end
  end
  
  def youtube_callback
    # Handle YouTube OAuth callback (when user returns from Google)
    # GOAL: INSTANT redirect to dashboard - NO job enqueueing here
    connection_start_time = Time.current
    
    begin
      # Log callback start with comprehensive details
      YoutubeConnectionLogger.log_oauth_callback_start(
        current_user.id,
        has_code: params[:code].present?,
        has_error: params[:error].present?,
        error_type: params[:error]
      )
      
      # Handle OAuth errors from Google
      if params[:error].present?
        error_description = params[:error_description] || params[:error]
        Rails.logger.error "[YouTube::OAuth::Callback] OAuth error from Google: #{error_description}"
        
        case params[:error]
        when 'access_denied'
          redirect_to subscriptions_path, alert: "YouTube authorization was cancelled. Please try again if you'd like to connect your account."
        else
          redirect_to subscriptions_path, alert: "YouTube authorization failed: #{error_description}. Please try again."
        end
        return
      end
      
      unless params[:code].present?
        Rails.logger.error "[YouTube::OAuth::Callback] No authorization code received"
        redirect_to subscriptions_path, alert: "YouTube authorization was not completed. Please try again."
        return
      end
      
      # Initialize service with timeout protection
      youtube_service = YoutubeService.new
      
      if params[:code].present?
        # User authorized and Google sent back auth code
        redirect_uri = request.base_url + auth_youtube_callback_path
        Rails.logger.info "[YouTube::OAuth::Callback] Redirect URI: #{redirect_uri}"
        
        # Exchange code for token - this is the ONLY synchronous operation
        token_exchange_start = Time.current
        token_data = youtube_service.exchange_code_for_token(params[:code], redirect_uri)
        token_exchange_duration = Time.current - token_exchange_start
        
        YoutubeConnectionLogger.log_token_exchange(
          current_user.id,
          success: true,
          duration: token_exchange_duration
        )
        Rails.logger.info "[YouTube::OAuth::Callback] Token exchange successful - expires in #{token_data['expires_in']} seconds"
        
        # Determine if Analytics API is available based on granted scopes
        has_analytics_scope = token_data['scope']&.include?('yt-analytics.readonly') || false
        Rails.logger.info "[YouTube::OAuth::Callback] Analytics scope granted: #{has_analytics_scope}"
        
        # Get Google account ID to separate multiple Google accounts
        google_account_id = youtube_service.get_google_account_id(token_data['access_token'])
        Rails.logger.info "[YouTube::OAuth::Callback] Google account ID: #{google_account_id}"
        
        # Discover channels immediately - this is fast and necessary for proper data structure
        Rails.logger.info "[YouTube::OAuth::Callback] Discovering channels for immediate setup..."
        
        channel_discovery_start = Time.current
        all_channels = youtube_service.get_all_channels_info(token_data['access_token'])
        channel_discovery_duration = Time.current - channel_discovery_start
        
        YoutubeConnectionLogger.log_channel_discovery(
          current_user.id,
          channels_found: all_channels.size,
          duration: channel_discovery_duration
        )
        Rails.logger.info "[YouTube::OAuth::Callback] Found #{all_channels.size} channels for user ##{current_user.id}"
        
        if all_channels.empty?
          Rails.logger.error "[YouTube::OAuth::Callback] No channels found for user ##{current_user.id}"
          redirect_to subscriptions_path, alert: "No YouTube channels found. Please make sure you have at least one channel."
          return
        end
        
        # Process each channel - create or update subscriptions with initial_jobs_enqueued = false
        created_subscriptions = []
        updated_subscriptions = []
        
        all_channels.each do |channel_info|
          Rails.logger.info "[YouTube::OAuth::Callback] Processing channel: #{channel_info[:title]} (#{channel_info[:channel_id]})"
          
          # MULTI-CHANNEL FIX: Create or update subscription for THIS SPECIFIC channel
          # Look for existing subscription for this exact channel only
          subscription = current_user.subscriptions.where(
            platform: 'youtube', 
            channel_id: channel_info[:channel_id]
          ).first_or_initialize
          
          if subscription.persisted?
            Rails.logger.info "[YouTube::OAuth::Callback] 🔄 Found existing subscription for channel #{channel_info[:channel_id]} (#{subscription.id})"
          else
            Rails.logger.info "[YouTube::OAuth::Callback] 🆕 Creating NEW subscription for channel #{channel_info[:channel_id]}"
          end
          
          is_new_subscription = subscription.new_record?
          
          # Check if scope changed to include analytics (need re-fetch)
          old_scope = subscription.scope.to_s
          new_scope = token_data['scope'].to_s
          scope_upgraded = !old_scope.include?('yt-analytics.readonly') && new_scope.include?('yt-analytics.readonly')
          
          # Always reset initial_jobs_enqueued for OAuth connections to ensure fresh data fetch
          # This ensures loading states work correctly and data is always refreshed
          should_reset_jobs = true
          
          subscription.assign_attributes(
            auth_token: token_data['access_token'],
            refresh_token: token_data['refresh_token'],
            expires_at: Time.current + token_data['expires_in'].seconds,
            scope: token_data['scope'],
            account_name: channel_info[:title],
            account_username: channel_info[:title],
            active: true,
            token_refresh_failures: 0,
            enable_realtime: true,
            initial_jobs_enqueued: should_reset_jobs ? false : subscription.initial_jobs_enqueued,
            google_account_id: google_account_id
          )
          
          Rails.logger.info "[YouTube::OAuth::Callback] Subscription ##{subscription.id}: new=#{is_new_subscription}, scope_upgraded=#{scope_upgraded}, should_reset_jobs=#{should_reset_jobs}"
          
          subscription.save!
          
          # Clear ALL user cache for fresh data after connection/reconnection
          clear_all_user_cache(current_user) if subscription.platform == 'youtube'
          
          if is_new_subscription
            created_subscriptions << subscription
            Rails.logger.info "[YouTube::OAuth::Callback] Created new subscription ##{subscription.id} for channel #{channel_info[:title]}"
          else
            updated_subscriptions << subscription
            Rails.logger.info "[YouTube::OAuth::Callback] Updated existing subscription ##{subscription.id} for channel #{channel_info[:title]}"
          end
        end
        
        all_subscriptions = created_subscriptions + updated_subscriptions
        primary_subscription = all_subscriptions.first # Use first channel as primary for redirect
        
        # Track platform connection (no job enqueueing)
        begin
          PosthogService.track_platform_connection(
            user: current_user,
            platform: 'youtube', 
            connection_type: has_analytics_scope ? 'analytics_api' : 'basic',
            success: true,
            metadata: {
              channels_connected: all_subscriptions.count,
              channels_created: created_subscriptions.count,
              channels_updated: updated_subscriptions.count
            }
          )
        rescue => e
          Rails.logger.warn "[YouTube::OAuth::Callback] PostHog tracking failed: #{e.message}"
        end
        
        # INSTANT redirect to dashboard - jobs will be enqueued by dashboard controller
        if all_subscriptions.count > 1
          message = "✅ Connected #{all_subscriptions.count} YouTube channels! Syncing data across all channels..."
          message += " You can switch between channels or view combined analytics using the channel dropdown."
        else
          message = "✅ Connected YouTube! Syncing data..."
          message += " You can connect additional channels anytime from the Linked Accounts page."
        end
        message += " Analytics API enabled!" if has_analytics_scope
        
        connection_duration = Time.current - connection_start_time
        
        # Log successful OAuth completion
        YoutubeConnectionLogger.log_oauth_completion(
          current_user.id,
          success: true,
          channels_connected: all_subscriptions.count,
          duration: connection_duration
        )
        
        Rails.logger.info "[YouTube::OAuth::Callback] 🚀 Connection completed in #{connection_duration.round(2)}s - redirecting to dashboard"
        redirect_to dashboard_path(channel: primary_subscription.id, status: 'loading_youtube'), notice: message
      else
        # This shouldn't happen due to earlier validation, but handle gracefully
        Rails.logger.error "[YouTube::OAuth::Callback] Unexpected: No authorization code in final processing"
        redirect_to subscriptions_path, alert: "YouTube authorization was not completed. Please try again."
      end
      
    rescue Timeout::Error => e
      connection_duration = Time.current - connection_start_time
      YoutubeConnectionLogger.log_oauth_completion(
        current_user.id,
        success: false,
        duration: connection_duration,
        error: "Timeout: #{e.message}"
      )
      Rails.logger.error "[YouTube::OAuth::Callback] Timeout error: #{e.message}"
      redirect_to subscriptions_path, alert: "Connection timeout during YouTube setup. Please check your internet connection and try again."
      
    rescue JSON::ParserError => e
      Rails.logger.error "[YouTube::OAuth::Callback] JSON parsing error: #{e.message}"
      redirect_to subscriptions_path, alert: "Invalid response from YouTube. Please try again or contact support if the problem persists."
      
    rescue Net::HTTPError, Net::HTTPBadResponse => e
      Rails.logger.error "[YouTube::OAuth::Callback] HTTP error: #{e.message}"
      redirect_to subscriptions_path, alert: "Network error connecting to YouTube. Please check your connection and try again."
      
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.error "[YouTube::OAuth::Callback] Database validation error: #{e.message}"
      redirect_to subscriptions_path, alert: "Failed to save YouTube connection. Please try again or contact support."
      
    rescue => e
      connection_duration = Time.current - connection_start_time
      
      # Log comprehensive error details
      YoutubeConnectionLogger.log_oauth_completion(
        current_user.id,
        success: false,
        duration: connection_duration,
        error: "#{e.class.name}: #{e.message}"
      )
      
      Rails.logger.error "[YouTube::OAuth::Callback] Unexpected error after #{connection_duration.round(2)}s: #{e.class.name} - #{e.message}"
      Rails.logger.error "[YouTube::OAuth::Callback] Backtrace: #{e.backtrace.first(10).join('\n')}"
      
      # Enhanced error message based on error type
      error_message = case e.message
      when /SSL_connect/, /certificate verify failed/
        "SSL connection error. Please check your internet connection and try again."
      when /timeout/i
        "Connection timeout. Please try again with a stable internet connection."
      when /unauthorized/i, /invalid_grant/
        "Authorization expired or invalid. Please try connecting again."
      else
        "Failed to connect YouTube account. Please try again or contact support if the problem persists."
      end
      
      redirect_to subscriptions_path, alert: error_message
    end
  end


  
  # TikTok OAuth methods removed - TikTok support discontinued
  # All TikTok-related OAuth functionality has been removed from the application

  def destroy
    platform_name = @subscription.platform
    # Check if this is an individual channel disconnect (default) or account-level disconnect
    disconnect_all = params[:disconnect_all] == 'true'
    
    begin
      if disconnect_all
        Rails.logger.info "🔌 Starting full account disconnect for #{platform_name} (subscription #{@subscription.id})"
        # Find ALL related subscriptions for the same account
        related_subscriptions = find_all_related_subscriptions(@subscription)
      else
        Rails.logger.info "🔌 Starting individual channel disconnect for #{platform_name} (subscription #{@subscription.id}: #{@subscription.account_name})"
        # Only disconnect this specific channel
        related_subscriptions = [@subscription]
      end
      
      Rails.logger.info "🔍 Will disconnect #{related_subscriptions.count} subscription(s): #{related_subscriptions.map { |s| "#{s.id} (#{s.account_name})" }.join(', ')}"
      
      # Mark selected subscriptions as inactive
      related_subscriptions.each do |subscription|
        Rails.logger.info "🔌 Marking subscription #{subscription.id} (#{subscription.account_name}) as inactive"
        subscription.update_columns(
          active: false,
          auth_token: nil,
          refresh_token: nil,
          expires_at: nil,
          scope: nil,
          initial_jobs_enqueued: false,
          updated_at: Time.current
        )
      end

      # PRODUCTION FIX: Clear stale jobs and cache immediately
      begin
        require 'sidekiq/api'
        
        # Remove jobs for these specific subscription IDs
        related_subscription_ids = related_subscriptions.pluck(:id)
        jobs_cleared = 0
        
        [Sidekiq::Queue.new, Sidekiq::RetrySet.new, Sidekiq::ScheduledSet.new].each do |queue|
          queue.each do |job|
            if job.args.any? { |arg| related_subscription_ids.include?(arg) }
              Rails.logger.info "🧹 Removing stale job: #{job.jid} for subscription #{job.args}"
              job.delete
              jobs_cleared += 1
            end
          end
        end
        
        # Clear cache keys related to this user's data
        cache_keys_cleared = 0
        ["dashboard_kpis_#{current_user.id}", "youtube_metrics_#{current_user.id}", "platform_stats_#{current_user.id}"].each do |key_pattern|
          if Rails.cache.delete_matched("#{key_pattern}*")
            cache_keys_cleared += 1
          end
        end
        
        Rails.logger.info "✅ Cleared #{jobs_cleared} stale jobs and #{cache_keys_cleared} cache patterns"
      rescue => e
        Rails.logger.warn "⚠️  Could not clear jobs/cache during disconnect: #{e.message}"
      end

      # Enqueue enhanced cleanup job for ALL related subscriptions
      EnhancedDisconnectJob.perform_async(current_user.id, related_subscriptions.pluck(:id), true)

      # Report how many accounts were cleaned up
      message = if related_subscriptions.count > 1
        "#{platform_name.capitalize} account disconnected (cleaned up #{related_subscriptions.count} duplicate connections)."
      else
        "#{platform_name.capitalize} account disconnected."
      end

      respond_to do |format|
        format.html { redirect_to subscriptions_path, notice: message }
        format.json { render json: { status: 'queued', cleaned_count: related_subscriptions.count }, status: :accepted }
      end
    rescue => e
      Rails.logger.error "❌ Failed to enqueue enhanced disconnect for #{platform_name}: #{e.message}"
      respond_to do |format|
        format.html { redirect_to subscriptions_path, alert: "Failed to disconnect #{platform_name} account. Please try again." }
        format.json { render json: { error: 'enqueue_failed' }, status: :internal_server_error }
      end
    end
  end
  
  private

  def clear_all_user_cache(user)
    # Clear ALL cache entries for this user (not just subscription-specific)
    cache_patterns = [
      "dashboard_instant_#{user.id}_*",
      "dashboard_kpis_#{user.id}*",
      "kpi_data_#{user.id}*",
      "chart_data_#{user.id}*",
      "platform_stats_#{user.id}*",
      "top_videos_#{user.id}*",
      "youtube_metrics_#{user.id}_*",
      "yt_estimates_v2_#{user.id}_*",
      "yt_multi_estimates_v2_#{user.id}_*"
    ]

    cache_patterns.each do |pattern|
      Rails.cache.delete_matched(pattern)
    end

    Rails.logger.info "[OAuth::Cache] 🧹 Cleared ALL cache for user #{user.id} after subscription change"
  end

  def set_subscription
    @subscription = current_user.subscriptions.active.find(params[:id])
  end
  
  # Find ALL subscriptions related to the same account (including inactive ones)
  def find_all_related_subscriptions(subscription)
    case subscription.platform
    when 'youtube'
      # Find by channel_id OR google_account_id to catch all variations
      related = current_user.subscriptions.where(platform: 'youtube')
      
      if subscription.channel_id.present?
        related = related.where(channel_id: subscription.channel_id)
      elsif subscription.google_account_id.present?
        related = related.where(google_account_id: subscription.google_account_id)
      elsif subscription.account_name.present?
        # Fallback to account name matching
        related = related.where(account_name: subscription.account_name)
      end
      
      Rails.logger.info "🔍 YouTube detection - Channel ID: #{subscription.channel_id}, Google Account: #{subscription.google_account_id}, Account: #{subscription.account_name}"
      related.to_a
    when 'tiktok'
      # Find by account_name or external_id
      related = current_user.subscriptions.where(platform: 'tiktok')
      
      if subscription.account_name.present?
        related = related.where(account_name: subscription.account_name)
      end
      
      related.to_a
    else
      # For other platforms, just return the single subscription
      [subscription]
    end
  end
  
  def clear_stale_youtube_jobs_for_user(user)
    require 'sidekiq/api'
    
    # Get current active subscription IDs for this user
    current_subscription_ids = user.subscriptions.active.where(platform: 'youtube').pluck(:id)
    Rails.logger.info "[YouTube::JobCleanup] User #{user.id} has active subscription IDs: #{current_subscription_ids}"
    
    cleared_count = 0
    
    # Clear jobs from default queue
    queue = Sidekiq::Queue.new('default')
    queue.each do |job|
      # Check if it's a YouTube job with subscription ID argument
      if youtube_job_with_subscription_id?(job) && job.args.first.is_a?(Integer)
        subscription_id = job.args.first
        
        # If this subscription ID doesn't exist anymore, delete the job
        unless current_subscription_ids.include?(subscription_id)
          Rails.logger.info "[YouTube::JobCleanup] Clearing stale job #{job.jid} for deleted subscription #{subscription_id}"
          job.delete
          cleared_count += 1
        end
      end
    end
    
    # Clear from retry set
    retry_set = Sidekiq::RetrySet.new
    retry_set.each do |job|
      if youtube_job_with_subscription_id?(job) && job.args.first.is_a?(Integer)
        subscription_id = job.args.first
        unless current_subscription_ids.include?(subscription_id)
          Rails.logger.info "[YouTube::JobCleanup] Clearing stale retry job #{job.jid} for deleted subscription #{subscription_id}"
          job.delete
          cleared_count += 1
        end
      end
    end
    
    Rails.logger.info "[YouTube::JobCleanup] Cleared #{cleared_count} stale YouTube jobs for user #{user.id}"
    cleared_count
  end
  
  def youtube_job_with_subscription_id?(job)
    youtube_jobs = [
      'FetchYoutubeAnalyticsJob',
      'FetchYoutubeVideosJob',
      'YoutubeViewSnapshotJob'
    ]
    youtube_jobs.include?(job.klass) && job.args.any?
  end
  
  def subscription_params
    params.require(:subscription).permit(:tiktok_uid, :auth_token, :platform)
  end
  
  def create_initial_snapshot(subscription)
    # Create an initial analytics snapshot to avoid validation errors
    # Only create if one doesn't exist for today
    today = Date.current
    
    unless subscription.analytics_snapshots.exists?(snapshot_date: today)
      subscription.analytics_snapshots.create!(
        snapshot_date: today,
        follower_count: 0,
        total_views: 0,
        total_likes: 0,
        revenue_cents: 0
      )
    end
    
    # Also create a daily stat record
    unless subscription.daily_stats.exists?(date: today)
      subscription.daily_stats.create!(
        date: today,
        views: 0,
        followers: 0,
        revenue: 0,
        platform: subscription.platform
      )
    end
  end


end
