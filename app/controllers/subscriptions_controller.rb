class SubscriptionsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_subscription, only: [:destroy]
  
  def index
    @subscriptions = current_user.subscriptions.all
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
    begin
      youtube_service = YoutubeService.new
      
      # Debug: Check if we have proper credentials
      Rails.logger.info "YouTube OAuth Callback - Client ID present: #{ENV['YOUTUBE_CLIENT_ID'].present?}"
      Rails.logger.info "YouTube OAuth Callback - Client Secret present: #{ENV['YOUTUBE_CLIENT_SECRET'].present?}"
      Rails.logger.info "YouTube OAuth Callback - API Key present: #{ENV['YOUTUBE_API_KEY'].present?}"
      Rails.logger.info "YouTube OAuth Callback - Code parameter: #{params[:code].present?}"
      
      if params[:code].present?
        # User authorized and Google sent back auth code
        redirect_uri = request.base_url + auth_youtube_callback_path
        Rails.logger.info "YouTube OAuth Callback - Redirect URI: #{redirect_uri}"
        
        token_data = youtube_service.exchange_code_for_token(params[:code], redirect_uri)
        Rails.logger.info "YouTube OAuth Callback - Token exchange successful"
        
        # Get channel information
        channel_info = youtube_service.get_channel_info(token_data['access_token'])
        Rails.logger.info "YouTube OAuth Callback - Channel info: #{channel_info.inspect}"
        
        # Check if we already have this YouTube account
        existing = current_user.subscriptions.find_by(platform: 'youtube', channel_id: channel_info[:channel_id])
        
        # Determine if Analytics API is available based on granted scopes
        has_analytics_scope = token_data['scope']&.include?('yt-analytics.readonly') || false
        
        if existing
          # Update the existing subscription with latest channel details
          existing.update!(
            auth_token: token_data['access_token'],
            refresh_token: token_data['refresh_token'],
            expires_at: Time.current + token_data['expires_in'].seconds,
            scope: token_data['scope'],
            account_name: channel_info[:title],
            active: true
          )

          # Store latest credentials in YoutubeAnalyticsData table
          YoutubeAnalyticsData.find_or_initialize_by(subscription_id: existing.id, date: Date.current).update!(
            channel_id: channel_info[:channel_id],
            access_token: token_data['access_token'],
            refresh_token: token_data['refresh_token'],
            expires_at: Time.current + token_data['expires_in'].seconds,
            fetched_at: Time.current
          )

          # PRIORITY: Fetch official Analytics API data immediately for reconnection
          begin
            Rails.logger.info "🔄 [YouTube::Reconnect] Starting immediate Analytics API fetch for user ##{current_user.id}"
            
            youtube_service = YoutubeService.new(existing)
            if youtube_service.analytics_api_available?
              Rails.logger.info "✅ [YouTube::Reconnect] Analytics API available - fetching official data"
              
              # Fetch full 28 days for reconnection (comprehensive data)
              end_date = Date.yesterday
              start_date = end_date - 27.days
              
              success = youtube_service.fetch_and_store_analytics_data(start_date, end_date)
              if success
                Rails.logger.info "✅ [YouTube::Reconnect] Analytics API fetch completed successfully"
              else
                Rails.logger.warn "⚠️ [YouTube::Reconnect] Analytics API fetch failed, using background job"
                FetchYoutubeDataJob.perform_async(existing.id)
              end
            else
              Rails.logger.warn "⚠️ [YouTube::Reconnect] Analytics API not available, using background job"
              FetchYoutubeDataJob.perform_async(existing.id)
            end
          rescue => e
            Rails.logger.error "❌ [YouTube::Reconnect] Failed to refresh data immediately: #{e.message}"
            FetchYoutubeDataJob.perform_async(existing.id)
          end

          # Enqueue video fetch job
          # Fetch videos immediately for better UX
          begin
            FetchYoutubeVideosJob.new.perform(existing.id)
          rescue => e
            Rails.logger.error "Failed to fetch YouTube videos immediately: #{e.message}"
            FetchYoutubeVideosJob.perform_async(existing.id)
          end
          message = "YouTube account reconnected successfully."
          message += " Analytics API enabled!" if has_analytics_scope
          redirect_to dashboard_path, notice: message
        else
          # Create a new subscription
          subscription = current_user.subscriptions.create!(
            tiktok_uid: channel_info[:channel_id], # Using this field for all platform IDs
            channel_id: channel_info[:channel_id],
            account_name: channel_info[:title],
            account_username: channel_info[:title],
            auth_token: token_data['access_token'],
            refresh_token: token_data['refresh_token'],
            expires_at: Time.current + token_data['expires_in'].seconds,
            scope: token_data['scope'],
            platform: 'youtube',
            active: true,
            enable_realtime: true
          )

          # Save credentials to YoutubeAnalyticsData table
          YoutubeAnalyticsData.find_or_initialize_by(subscription_id: subscription.id, date: Date.current).update!(
            channel_id: channel_info[:channel_id],
            access_token: token_data['access_token'],
            refresh_token: token_data['refresh_token'],
            expires_at: Time.current + token_data['expires_in'].seconds,
            fetched_at: Time.current
          )
          
          # Track platform connection server-side (critical event)
          PosthogService.track_platform_connection(
            user: current_user,
            platform: 'youtube',
            connection_type: has_analytics_scope ? 'analytics_api' : 'basic',
            success: true
          )
          
          # Create initial analytics snapshot to avoid validation errors
          create_initial_snapshot(subscription)
          
          # Store subscription ID in session for background processing
          session[:youtube_connecting_subscription_id] = subscription.id
          
          Rails.logger.info "🚀 [YouTube::NewConnection] User ##{current_user.id} - redirecting to loading screen immediately"
          
          message = "YouTube account connected successfully."
          message += " Analytics API enabled!" if has_analytics_scope
          
          # IMMEDIATE redirect to loading screen - no heavy processing before this
          redirect_to youtube_connecting_path(subscription_id: subscription.id), notice: message
        end
      else
        # No code parameter - this shouldn't happen in callback, but handle gracefully
        Rails.logger.error "YouTube callback error: No authorization code received"
        redirect_to subscriptions_path, alert: "YouTube authorization was cancelled or failed. Please try again."
      end
    rescue => e
      Rails.logger.error "YouTube callback error: #{e.message}"
      Rails.logger.error "YouTube callback backtrace: #{e.backtrace.first(5).join('\n')}"
      redirect_to subscriptions_path, alert: "Failed to connect YouTube account: #{e.message}. Please try again."
    end
  end

  def youtube_connecting
    # Loading page that shows progress while data is being fetched
    @subscription_id = params[:subscription_id] || session[:youtube_connecting_subscription_id]
    @subscription = current_user.subscriptions.find_by(id: @subscription_id) if @subscription_id
    
    unless @subscription
      if request.xhr?
        render json: { error: "YouTube connection session expired." }, status: 404
      else
        redirect_to dashboard_path, alert: "YouTube connection session expired."
      end
      return
    end
    
    # Set connection start time BEFORE checking job trigger cache
    connection_start_time = Rails.cache.read("youtube_connection_start_#{@subscription.id}")
    unless connection_start_time
      connection_start_time = Time.current
      Rails.cache.write("youtube_connection_start_#{@subscription.id}", connection_start_time, expires_in: 10.minutes)
      Rails.logger.info "[YouTube::Timer] Started connection timer at #{connection_start_time}"
    else
      Rails.logger.info "[YouTube::Timer] Using existing connection timer from #{connection_start_time}"
    end

    # Check if this is the first time visiting the loading screen (trigger background jobs)
    cache_key = "youtube_jobs_triggered_#{@subscription.id}"
    unless Rails.cache.read(cache_key)
      Rails.logger.info "🚀 [YouTube::LoadingScreen] Starting comprehensive data fetch for user ##{current_user.id}"
      
      # Set cache to prevent duplicate job triggers
      Rails.cache.write(cache_key, true, expires_in: 10.minutes)
      
      # PRIORITY 1: Fetch official Analytics API data in background
      begin
        Rails.logger.info "✅ [YouTube::LoadingScreen] Scheduling Analytics API fetch"
        # Use the dedicated service that populates youtube_daily_metrics table
        youtube_service = YoutubeService.new(@subscription)
        if youtube_service.analytics_api_available?
          # Use both jobs to ensure data gets into the right tables
          FetchYoutubeAnalyticsJob.perform_async(current_user.id)
          # Also trigger the daily metrics service that the loading screen actually looks for
          DailyYoutubeSyncJob.perform_async(current_user.id)
        end
      rescue => e
        Rails.logger.error "❌ [YouTube::LoadingScreen] Failed to schedule analytics fetch: #{e.message}"
      end
      
      # PRIORITY 2: Fetch videos in background
      begin
        Rails.logger.info "✅ [YouTube::LoadingScreen] Scheduling video fetch"
        FetchYoutubeVideosJob.perform_async(@subscription.id)
      rescue => e
        Rails.logger.error "❌ [YouTube::LoadingScreen] Failed to schedule video fetch: #{e.message}"
      end
      
      # PRIORITY 3: Generate view snapshots for estimation
      begin
        Rails.logger.info "✅ [YouTube::LoadingScreen] Scheduling view snapshots"
        YoutubeViewSnapshotJob.perform_async(current_user.id)
      rescue => e
        Rails.logger.error "❌ [YouTube::LoadingScreen] Failed to schedule snapshot job: #{e.message}"
      end
      
      # PRIORITY 4: Schedule a follow-up job to populate estimates after analytics data arrives
      begin
        Rails.logger.info "✅ [YouTube::LoadingScreen] Scheduling metrics population"
        # Delay this slightly to let analytics data populate first
        GenerateDailyViewTrackingJob.perform_in(30.seconds, @subscription.id) if defined?(GenerateDailyViewTrackingJob)
      rescue => e
        Rails.logger.error "❌ [YouTube::LoadingScreen] Failed to schedule metrics job: #{e.message}"
      end
    end
    
    # Get current progress data - use same date range as YoutubeDailyMetricsService
    # Use yesterday as end date to match YouTube Studio behavior
    end_date = Date.yesterday
    start_date = end_date - 27.days
    
    # Get real analytics data (from YouTube API)
    real_metrics_count = current_user.youtube_daily_metrics
                                    .where(analytics_date: start_date..end_date)
                                    .where(api_status: 'success')
                                    .count
    
    # Get estimated data
    estimated_metrics_count = current_user.youtube_daily_metrics
                                         .where(analytics_date: start_date..end_date)
                                         .where(api_status: 'estimated')
                                         .count
    
    # Get total metrics (real + estimated)
    total_metrics_count = current_user.youtube_daily_metrics
                                     .where(analytics_date: start_date..end_date)
                                     .where(api_status: ['success', 'estimated'])
                                     .count
    
    videos_count = @subscription.youtube_videos.count
    
    # Calculate connection duration (connection_start_time already set above)
    connection_duration = Time.current - connection_start_time
    
    # Determine current step and progress
    current_step, step_message, progress_percentage = determine_connection_step(
      real_metrics_count, estimated_metrics_count, total_metrics_count, videos_count, connection_duration
    )
    
    # Consider connection complete when we have sufficient data and enough time has passed
    has_sufficient_data = total_metrics_count >= 20 || (total_metrics_count >= 15 && videos_count >= 10)
    has_been_running_long_enough = connection_duration >= 45.seconds
    data_sufficient = has_sufficient_data && has_been_running_long_enough
    
    Rails.logger.info "[YouTube::Connecting] Step: #{current_step}, Real: #{real_metrics_count}, Estimated: #{estimated_metrics_count}, Videos: #{videos_count}, Duration: #{connection_duration.round}s, Sufficient: #{data_sufficient}"
    
    # Handle AJAX requests for progress updates
    if request.xhr?
      render json: {
        current_step: current_step,
        step_message: step_message,
        real_metrics_count: real_metrics_count,
        estimated_metrics_count: estimated_metrics_count,
        total_metrics_count: total_metrics_count,
        videos_count: videos_count,
        progress_percentage: progress_percentage,
        data_sufficient: data_sufficient,
        connection_duration: connection_duration.round,
        status: data_sufficient ? 'completed' : 'in_progress'
      }
      return
    end
    
    if data_sufficient
      # Data fetching complete, clear session and redirect to dashboard
      session.delete(:youtube_connecting_subscription_id)
      Rails.cache.delete("youtube_jobs_triggered_#{@subscription.id}")
      Rails.cache.delete("youtube_connection_start_#{@subscription.id}")
      Rails.logger.info "[YouTube::Connecting] Data loading complete - redirecting to dashboard"
      redirect_to dashboard_path, notice: "YouTube analytics data loaded successfully!"
    else
      # Still loading, show progress page with step-based messaging
      @current_step = current_step
      @step_message = step_message
      @progress_percentage = progress_percentage
      @real_metrics_count = real_metrics_count
      @estimated_metrics_count = estimated_metrics_count
      @total_metrics_count = total_metrics_count
      @videos_count = videos_count
      @connection_duration = connection_duration.round
      @estimated_time = calculate_estimated_time(current_step, connection_duration)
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

  def calculate_progress_percentage(metrics_count, videos_count)
    metrics_progress = [(metrics_count.to_f / 28) * 80, 80].min # 80% for metrics
    videos_progress = videos_count > 0 ? 15 : 0 # 15% for videos
    setup_progress = (metrics_count >= 15) ? 5 : 0 # 5% for setup
    
    [metrics_progress + videos_progress + setup_progress, 100].min.round
  end

  def determine_connection_step(real_metrics_count, estimated_metrics_count, total_metrics_count, videos_count, connection_duration)
    # Step 4: Dashboard ready - sufficient data and time
    if (total_metrics_count >= 20 || (total_metrics_count >= 15 && videos_count >= 10)) && connection_duration >= 45.seconds
      progress = 100
      return 4, "Loading dashboard", progress
    end
    
    # Step 3: Loading videos - have some analytics, now getting videos
    if real_metrics_count >= 10 || estimated_metrics_count >= 10
      progress = 60 + [(videos_count.to_f / 50) * 30, 30].min # 60-90%
      return 3, "Loading videos", progress.round
    end
    
    # Step 2: Estimating views - have some real data, generating estimates
    if real_metrics_count >= 5
      progress = 30 + [(estimated_metrics_count.to_f / 20) * 30, 30].min # 30-60%
      return 2, "Estimating views...", progress.round
    end
    
    # Step 1: Pulling real views - initial analytics fetch
    if connection_duration >= 5.seconds
      progress = 5 + [(real_metrics_count.to_f / 28) * 25, 25].min # 5-30%
      return 1, "Pulling real views", progress.round
    end
    
    # Step 0: Initializing
    progress = [connection_duration.to_f / 10 * 5, 5].min # 0-5%
    return 0, "Connecting to YouTube", progress.round
  end

  def calculate_estimated_time(current_step, connection_duration)
    remaining_time = case current_step
    when 0
      60 - connection_duration
    when 1
      50 - connection_duration
    when 2
      40 - connection_duration
    when 3
      20 - connection_duration
    when 4
      5
    else
      30
    end
    
    remaining_time = [remaining_time.round, 5].max
    "About #{remaining_time} seconds remaining"
  end
end
