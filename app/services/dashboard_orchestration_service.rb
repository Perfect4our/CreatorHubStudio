class DashboardOrchestrationService
  def initialize(user)
    @user = user
  end

  def trigger_full_refresh(immediate: true)
    Rails.logger.info "[DashboardOrchestration] 🎭 Starting full refresh for user #{@user.id} (immediate: #{immediate})"
    
    # Broadcast loading states for all components immediately
    broadcast_loading_states
    
    # Schedule jobs with optimal timing for UX
    if immediate
      schedule_immediate_jobs
    else
      schedule_standard_jobs
    end
  end

  def trigger_reconnection_refresh
    Rails.logger.info "[DashboardOrchestration] 🔄 Starting reconnection refresh for user #{@user.id}"
    
    # Clear any stale cache data
    clear_user_caches
    
    # Broadcast loading states
    broadcast_loading_states
    
    # Schedule immediate jobs for best reconnection UX
    schedule_immediate_jobs
  end

  private

  def broadcast_loading_states
    DataSyncChannel.broadcast_dashboard_loading(@user.id, {
      kpi: true,
      videos: true,
      insights: true,
      subscribers: true,
      views_chart: true
    })
  end

  def schedule_immediate_jobs
    # Get active YouTube subscriptions
    youtube_subscriptions = @user.subscriptions.active.where(platform: 'youtube')
    
    if youtube_subscriptions.any?
      # 1. Analytics first (foundation for everything) - IMMEDIATE
      youtube_subscriptions.each do |subscription|
        FetchYoutubeAnalyticsJob.perform_async(subscription.id)
      end
      
      # 2. Videos next (user sees results quickly) - 10 seconds delay
      youtube_subscriptions.each do |subscription|
        FetchYoutubeVideosJob.perform_in(10.seconds, subscription.id)
      end
      
      # 3. Live subscribers (for real-time counter) - 15 seconds delay
      FetchLiveSubscribersJob.perform_in(15.seconds, @user.id)
      
      Rails.logger.info "[DashboardOrchestration] ⏰ Scheduled immediate jobs for #{youtube_subscriptions.count} subscriptions"
    else
      Rails.logger.info "[DashboardOrchestration] ⏭️ No active YouTube subscriptions found"
    end
  end

  def schedule_standard_jobs
    # Standard timing for non-immediate refreshes
    youtube_subscriptions = @user.subscriptions.active.where(platform: 'youtube')
    
    if youtube_subscriptions.any?
      youtube_subscriptions.each do |subscription|
        FetchYoutubeAnalyticsJob.perform_in(30.seconds, subscription.id)
        FetchYoutubeVideosJob.perform_in(45.seconds, subscription.id)
      end
      
      FetchLiveSubscribersJob.perform_in(60.seconds, @user.id)
    end
  end

  def clear_user_caches
    Rails.cache.delete_matched("dashboard_stats_#{@user.id}*")
    Rails.cache.delete_matched("kpi_data_#{@user.id}*")
    Rails.cache.delete_matched("chart_data_#{@user.id}*")
    Rails.cache.delete_matched("platform_stats_#{@user.id}*")
    Rails.cache.delete_matched("top_videos_#{@user.id}*")
    
    Rails.logger.info "[DashboardOrchestration] 🧹 Cleared user caches"
  end
end
