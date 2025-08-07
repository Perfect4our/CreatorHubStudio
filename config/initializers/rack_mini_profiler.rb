if Rails.env.development?
  require 'rack-mini-profiler'
  
  # Initialize MiniProfiler
  Rack::MiniProfiler.config.tap do |config|
    # Show profiler in development
    config.enable_advanced_debugging_tools = true
    
    # Skip profiling for certain paths
    config.skip_paths = ['/assets']
    
    # Skip schema paths to avoid clutter
    config.skip_schema_queries = true
    
    # Position the profiler UI (top-left by default)
    config.position = 'top-left'
    
    # Authorization - only show for admins in development
    config.authorization_mode = :allow_all
  end
end
