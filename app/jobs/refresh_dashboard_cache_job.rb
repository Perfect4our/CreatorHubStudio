# Background job to refresh dashboard cache
# Runs in background to keep cached data fresh without blocking user experience

class RefreshDashboardCacheJob
  include Sidekiq::Worker
  
  sidekiq_options queue: 'default', retry: 2
  
  def perform(user_id, options = {})
    Rails.logger.info "[RefreshDashboardCache] Starting cache refresh for user #{user_id}"
    
    user = User.find_by(id: user_id)
    unless user
      Rails.logger.error "[RefreshDashboardCache] User #{user_id} not found"
      return
    end
    
    # Simulate controller context for cache refresh
    controller = PagesController.new
    controller.instance_variable_set(:@current_user, user)
    
    # Set up params to match the original request
    params = ActionController::Parameters.new({
      'platform' => options['platform'],
      'channel' => options['channel'],
      'time_window' => options['time_window'],
      'force_refresh' => true # Force fresh data load
    })
    controller.params = params
    
    begin
      # Load fresh dashboard data (will automatically cache it)
      controller.send(:load_dashboard_data)
      
      Rails.logger.info "[RefreshDashboardCache] ✅ Successfully refreshed cache for user #{user_id}"
      
      # Broadcast cache refresh completion to frontend
      ActionCable.server.broadcast(
        "data_sync_#{user_id}",
        {
          'event' => 'cache_refreshed',
          'timestamp' => Time.current.iso8601
        }
      )
      
    rescue => e
      Rails.logger.error "[RefreshDashboardCache] ❌ Failed to refresh cache for user #{user_id}: #{e.message}"
      Rails.logger.error "[RefreshDashboardCache] Backtrace: #{e.backtrace.first(5).join('\n')}"
    end
  end
end
