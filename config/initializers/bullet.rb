if defined?(Bullet) && Rails.env.development?
  Bullet.enable = true
  Bullet.alert = false  # Disable browser alert popups
  Bullet.bullet_logger = true
  Bullet.console = true
  Bullet.rails_logger = true
  Bullet.add_footer = false  # Also disable footer notifications
  Bullet.stacktrace_includes = [ "your_gem", "your_middleware" ]
  Bullet.stacktrace_excludes = [ "their_gem", "their_middleware", [ "my_file.rb", "my_method" ], [ "my_file.rb", 16..20 ] ]

  # Notify when N+1 queries are detected
  Bullet.n_plus_one_query_enable = true

  # Notify when unused eager loading is detected
  Bullet.unused_eager_loading_enable = true

  # Notify when a counter cache should be used but isn't
  Bullet.counter_cache_enable = true
end
