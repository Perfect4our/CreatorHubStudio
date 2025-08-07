class SubscriptionsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_subscription, only: [:destroy]
  
  def index
    @subscriptions = current_user.subscriptions.includes(:user).order(:platform, :account_name)
  rescue => e
    Rails.logger.error "Error in subscriptions#index: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")
    @subscriptions = []
    flash.now[:alert] = "There was an error loading your subscriptions. Please try refreshing the page."
  end

  def simple_index
    @subscriptions = current_user.subscriptions.all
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
        when 'tiktok'
          FetchTikTokDataJob.perform_async(@subscription.id)
        when 'youtube'
          FetchYoutubeDataJob.perform_async(@subscription.id)
        end
        
        redirect_to dashboard_path, notice: "#{@subscription.platform.capitalize} account successfully connected."
      else
        render :new, status: :unprocessable_entity
      end
    else
      # OAuth callback - determine platform and redirect
      platform = params[:platform] || 'tiktok'
      case platform
      when 'tiktok'
        if params[:code].present?
          tiktok_callback
        else
          tiktok_oauth_start
        end
      when 'youtube'
        youtube_oauth_start
      else
        redirect_to subscriptions_path, alert: "Unsupported platform: #{platform}"
      end
    end
  end
  
  def youtube_oauth_start
    # Start YouTube OAuth flow - redirect to Google
    begin
      youtube_service = YoutubeService.new
      
      # Debug: Check if we have proper credentials
      Rails.logger.info "YouTube OAuth Start - Client ID present: #{ENV['YOUTUBE_CLIENT_ID'].present?}"
      
      unless ENV['YOUTUBE_CLIENT_ID'].present?
        Rails.logger.error "YouTube OAuth Error: Missing YOUTUBE_CLIENT_ID environment variable"
        redirect_to subscriptions_path, alert: "YouTube integration is not properly configured. Please contact support."
        return
      end
      
      redirect_uri = request.base_url + auth_youtube_callback_path
      Rails.logger.info "YouTube OAuth Start - Redirect URI: #{redirect_uri}"
      
      # Check if Analytics API is requested
      analytics_enabled = params[:analytics] == 'true'
      oauth_url = youtube_service.oauth_url(redirect_uri, analytics_enabled)
      
      Rails.logger.info "YouTube OAuth Start - Generated OAuth URL: #{oauth_url}"
      redirect_to oauth_url, allow_other_host: true
    rescue => e
      Rails.logger.error "YouTube OAuth start error: #{e.message}"
      Rails.logger.error "YouTube OAuth start backtrace: #{e.backtrace.first(5).join('\n')}"
      redirect_to subscriptions_path, alert: "Failed to start YouTube authentication: #{e.message}. Please try again."
    end
  end
  
  def youtube_callback
    # Handle YouTube OAuth callback (when user returns from Google)
    # GOAL: INSTANT redirect to dashboard - NO job enqueueing here
    begin
      youtube_service = YoutubeService.new
      
      Rails.logger.info "[YouTube::OAuth::Callback] Starting callback for user ##{current_user.id}"
      Rails.logger.info "[YouTube::OAuth::Callback] Authorization code present: #{params[:code].present?}"
      
      if params[:code].present?
        # User authorized and Google sent back auth code
        redirect_uri = request.base_url + auth_youtube_callback_path
        Rails.logger.info "[YouTube::OAuth::Callback] Redirect URI: #{redirect_uri}"
        
        # Exchange code for token - this is the ONLY synchronous operation
        token_data = youtube_service.exchange_code_for_token(params[:code], redirect_uri)
        Rails.logger.info "[YouTube::OAuth::Callback] Token exchange successful - expires in #{token_data['expires_in']} seconds"
        
        # Determine if Analytics API is available based on granted scopes
        has_analytics_scope = token_data['scope']&.include?('yt-analytics.readonly') || false
        Rails.logger.info "[YouTube::OAuth::Callback] Analytics scope granted: #{has_analytics_scope}"
        
        # Discover channels immediately - this is fast and necessary for proper data structure
        Rails.logger.info "[YouTube::OAuth::Callback] Discovering channels for immediate setup..."
        
        all_channels = youtube_service.get_all_channels_info(token_data['access_token'])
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
          
          # Find or create subscription for this specific channel
          subscription = current_user.subscriptions.find_or_initialize_by(
            platform: 'youtube',
            channel_id: channel_info[:channel_id]
          )
          
          is_new_subscription = subscription.new_record?
          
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
            initial_jobs_enqueued: false, # Always reset to false - jobs will be enqueued by dashboard
            tiktok_uid: channel_info[:channel_id] # Store channel ID here
          )
          
          subscription.save!
          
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
        message = "✅ Connected YouTube! Syncing data..."
        message += " Analytics API enabled!" if has_analytics_scope
        
        Rails.logger.info "[YouTube::OAuth::Callback] 🚀 Redirecting to dashboard immediately - jobs will be enqueued there"
        redirect_to dashboard_path(channel: primary_subscription.id), notice: message
      else
        # No code parameter - authorization was cancelled or failed
        Rails.logger.error "[YouTube::OAuth::Callback] No authorization code received - user cancelled or OAuth failed"
        redirect_to subscriptions_path, alert: "YouTube authorization was cancelled or failed. Please try again."
      end
    rescue => e
      Rails.logger.error "[YouTube::OAuth::Callback] Error: #{e.class.name} - #{e.message}"
      Rails.logger.error "[YouTube::OAuth::Callback] Backtrace: #{e.backtrace.first(5).join('\n')}"
      
      # Graceful fallback to demo mode if enabled
      if ENV['DEMO_MODE'] == 'true'
        Rails.logger.info "[YouTube::OAuth::Callback] Falling back to demo mode"
        redirect_to dashboard_path, notice: "Connected to YouTube demo account (Demo Mode)."
      else
        redirect_to subscriptions_path, alert: "Failed to connect YouTube account: #{e.message}. Please try again."
      end
    end
  end


  
  def tiktok_oauth_start
    # Start TikTok OAuth flow - redirect to TikTok
    begin
      tiktok_service = TiktokService.new
      
      # Debug: Check if we have proper credentials
      Rails.logger.info "TikTok OAuth Start - Client ID present: #{ENV['TIKTOK_CLIENT_ID'].present?}"
      
      unless ENV['TIKTOK_CLIENT_ID'].present?
        Rails.logger.error "TikTok OAuth Error: Missing TIKTOK_CLIENT_ID environment variable"
        redirect_to subscriptions_path, alert: "TikTok integration is not properly configured. Please contact support."
        return
      end
      
      redirect_uri = request.base_url + auth_tiktok_callback_path
      Rails.logger.info "TikTok OAuth Start - Redirect URI: #{redirect_uri}"
      
      oauth_url = tiktok_service.oauth_url(redirect_uri)
      
      Rails.logger.info "TikTok OAuth Start - Generated OAuth URL: #{oauth_url}"
      redirect_to oauth_url, allow_other_host: true
    rescue => e
      Rails.logger.error "TikTok OAuth start error: #{e.message}"
      Rails.logger.error "TikTok OAuth start backtrace: #{e.backtrace.first(5).join('\n')}"
      redirect_to subscriptions_path, alert: "Failed to start TikTok authentication: #{e.message}. Please try again."
    end
  end
  
  def tiktok_callback
    # Handle TikTok OAuth callback (when user returns from TikTok)
    begin
      tiktok_service = TiktokService.new
      
      # Debug: Check if we have proper credentials
      Rails.logger.info "TikTok OAuth Callback - Client ID present: #{ENV['TIKTOK_CLIENT_ID'].present?}"
      Rails.logger.info "TikTok OAuth Callback - Client Secret present: #{ENV['TIKTOK_CLIENT_SECRET'].present?}"
      Rails.logger.info "TikTok OAuth Callback - Code parameter: #{params[:code].present?}"
      Rails.logger.info "TikTok OAuth Callback - State parameter: #{params[:state].present?}"
      
      if params[:code].present?
        # Verify state parameter to prevent CSRF attacks
        if params[:state].present? && Rails.cache.read("tiktok_oauth_state_#{params[:state]}")
          Rails.cache.delete("tiktok_oauth_state_#{params[:state]}")
          
          # User authorized and TikTok sent back auth code
          redirect_uri = request.base_url + auth_tiktok_callback_path
          Rails.logger.info "TikTok OAuth Callback - Redirect URI: #{redirect_uri}"
          
          begin
            token_data = tiktok_service.exchange_code_for_token(params[:code], redirect_uri, params[:state])
            Rails.logger.info "TikTok OAuth Callback - Token exchange successful"
            
            # Get user information
            user_info = tiktok_service.get_user_info(token_data['access_token'])
            Rails.logger.info "TikTok OAuth Callback - User info: #{user_info.inspect}"
            
            # Check if we already have this TikTok account
            existing = current_user.subscriptions.find_by(platform: 'tiktok', channel_id: user_info[:open_id])
            
            if existing
              # Update the existing subscription
              existing.update!(
                auth_token: token_data['access_token'],
                refresh_token: token_data['refresh_token'],
                expires_at: Time.current + token_data['expires_in'].seconds,
                scope: token_data['scope'],
                account_name: user_info[:display_name],
                active: true
              )

              YoutubeAnalyticsData.find_or_initialize_by(subscription_id: existing.id, date: Date.current).update!(
                channel_id: user_info[:open_id],
                access_token: token_data['access_token'],
                refresh_token: token_data['refresh_token'],
                expires_at: Time.current + token_data['expires_in'].seconds,
                fetched_at: Time.current
              )
              
              # Refresh TikTok data immediately
              begin
                FetchTikTokDataJob.new.perform(existing.id)
              rescue => e
                Rails.logger.error "Failed to refresh TikTok data immediately: #{e.message}"
                FetchTikTokDataJob.perform_async(existing.id)
              end
              
              redirect_to dashboard_path(platform: 'tiktok'), notice: "TikTok account reconnected successfully."
            else
              # Create a new subscription
              subscription = current_user.subscriptions.create!(
                tiktok_uid: user_info[:open_id],
                channel_id: user_info[:open_id],
                account_name: user_info[:display_name],
                account_username: user_info[:display_name],
                auth_token: token_data['access_token'],
                refresh_token: token_data['refresh_token'],
                expires_at: Time.current + token_data['expires_in'].seconds,
                scope: token_data['scope'],
                platform: 'tiktok',
                active: true,
                enable_realtime: true
              )
              
              # Track platform connection server-side (critical event)
              PosthogService.track_platform_connection(
                user: current_user,
                platform: 'tiktok',
                connection_type: 'api',
                success: true
              )
              
              # Create initial analytics snapshot to avoid validation errors
              create_initial_snapshot(subscription)
              
              # Start fetching TikTok data immediately (since Sidekiq may not be running)
              begin
                FetchTikTokDataJob.new.perform(subscription.id)
              rescue => e
                Rails.logger.error "Failed to fetch TikTok data immediately: #{e.message}"
                # Fallback to background job if available
                FetchTikTokDataJob.perform_async(subscription.id)
              end
              
              redirect_to dashboard_path(platform: 'tiktok'), notice: "TikTok account connected successfully! Real-time analytics enabled."
            end
          rescue => api_error
            Rails.logger.error "TikTok API error during callback: #{api_error.message}"
            
            # Fallback to mock data if API fails
            Rails.logger.info "Falling back to mock TikTok data due to API error"
            
            mock_response = {
              access_token: "mock_access_token_#{Time.now.to_i}",
              refresh_token: "mock_refresh_token_#{Time.now.to_i}",
              expires_in: 86400,
              scope: "user.info.basic,video.list",
              open_id: "tiktok_#{current_user.id}_#{Time.now.to_i}"
            }
            
            subscription = current_user.subscriptions.create!(
              tiktok_uid: mock_response[:open_id],
              channel_id: mock_response[:open_id],
              account_name: "TikTok Creator",
              account_username: "@tiktok_creator",
              auth_token: mock_response[:access_token],
              refresh_token: mock_response[:refresh_token],
              expires_at: Time.current + mock_response[:expires_in].seconds,
              scope: mock_response[:scope],
              platform: 'tiktok',
              active: true,
              enable_realtime: true
            )
            
            create_initial_snapshot(subscription)
            FetchTikTokDataJob.perform_async(subscription.id)
            
            redirect_to dashboard_path(platform: 'tiktok'), notice: "TikTok account connected successfully! (Demo mode - API unavailable)"
          end
        else
          Rails.logger.error "TikTok OAuth Callback - Invalid or missing state parameter"
          redirect_to subscriptions_path, alert: "TikTok authorization failed: Invalid state parameter. Please try again."
        end
      else
        # No code parameter - this shouldn't happen in callback, but handle gracefully
        Rails.logger.error "TikTok OAuth Callback - No authorization code received"
        redirect_to subscriptions_path, alert: "TikTok authorization was not completed. Please try again."
      end
    rescue => e
      Rails.logger.error "TikTok callback error: #{e.message}"
      Rails.logger.error "TikTok callback backtrace: #{e.backtrace.first(5).join('\n')}"
      redirect_to subscriptions_path, alert: "Failed to connect TikTok account: #{e.message}. Please try again."
    end
  end

  def destroy
    platform_name = @subscription.platform
    
    begin
      # Perform destruction in a transaction to ensure consistency
      ActiveRecord::Base.transaction do
        # Log the disconnection attempt
        Rails.logger.info "🔌 Disconnecting #{platform_name} account for user #{current_user.id} (subscription #{@subscription.id})"
        
        # Destroy the subscription (dependent records will be destroyed automatically)
        @subscription.destroy!
        
        Rails.logger.info "✅ Successfully disconnected #{platform_name} account"
      end
      
      respond_to do |format|
        format.html { redirect_to subscriptions_path, notice: "#{platform_name.capitalize} account disconnected successfully." }
        format.json { head :no_content }
      end
      
    rescue ActiveRecord::RecordNotDestroyed => e
      Rails.logger.error "❌ Failed to disconnect #{platform_name} account: #{e.message}"
      Rails.logger.error "Validation errors: #{@subscription.errors.full_messages.join(', ')}" if @subscription.errors.any?
      
      respond_to do |format|
        format.html { redirect_to subscriptions_path, alert: "Failed to disconnect #{platform_name} account. Please try again or contact support." }
        format.json { render json: { error: "Failed to disconnect account" }, status: :unprocessable_entity }
      end
      
    rescue ActiveRecord::InvalidForeignKey => e
      Rails.logger.error "❌ Foreign key constraint error disconnecting #{platform_name}: #{e.message}"
      
      respond_to do |format|
        format.html { redirect_to subscriptions_path, alert: "Cannot disconnect account due to existing data. Please contact support." }
        format.json { render json: { error: "Foreign key constraint error" }, status: :unprocessable_entity }
      end
      
    rescue StandardError => e
      Rails.logger.error "❌ Unexpected error disconnecting #{platform_name}: #{e.message}"
      Rails.logger.error "Backtrace: #{e.backtrace.first(5).join('\n')}"
      
      respond_to do |format|
        format.html { redirect_to subscriptions_path, alert: "An unexpected error occurred. Please try again or contact support." }
        format.json { render json: { error: "Unexpected error" }, status: :internal_server_error }
      end
    end
  end
  
  private
  
  def set_subscription
    @subscription = current_user.subscriptions.find(params[:id])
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
      'FetchYoutubeDataJob',
      'FetchYoutubeVideosJob', 
      'GenerateDailyViewTrackingJob'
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
