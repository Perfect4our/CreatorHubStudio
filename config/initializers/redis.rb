require 'redis'
require 'connection_pool'

# Configure Redis with connection pooling for performance
redis_url = ENV["REDIS_URL"] || "redis://localhost:6379/1"
redis_options = { 
  url: redis_url,
  timeout: 1,
  reconnect_attempts: 3,
  reconnect_delay: 0.5,
  reconnect_delay_max: 5
}

# For production with SSL Redis (like Heroku), skip SSL verification for self-signed certs
if Rails.env.production? && redis_url.start_with?('rediss://')
  redis_options[:ssl_params] = { verify_mode: OpenSSL::SSL::VERIFY_NONE }
  Rails.logger.info "🔧 Redis: Configuring SSL with certificate verification disabled for production"
end

# Configure Redis with fallback for development environment
if Rails.env.development?
  begin
    # Try to connect to Redis with connection pooling
    $redis_pool = ConnectionPool.new(size: 5, timeout: 5) do
      Redis.new(redis_options)
    end
    
    # Test connection
    $redis_pool.with { |conn| conn.ping }
    Rails.logger.info "Connected to Redis server with connection pool (size: 5)"
    
    # For backward compatibility, create a simple Redis connection
    $redis = Redis.new(redis_options)
  rescue Redis::CannotConnectError => e
    Rails.logger.warn "Redis connection failed: #{e.message}. Using memory store fallback."
    
    # Create a simple in-memory Redis mock for development
    class RedisMock
      def initialize
        @data = {}
        @pubsub_listeners = {}
      end
      
      def get(key)
        @data[key]
      end
      
      def set(key, value, opts = {})
        @data[key] = value
        "OK"
      end
      
      def del(key)
        @data.delete(key) ? 1 : 0
      end
      
      def exists?(key)
        @data.key?(key) ? 1 : 0
      end
      
      def expire(key, seconds)
        true
      end
      
      def publish(channel, message)
        listeners = @pubsub_listeners[channel] || []
        listeners.each { |callback| callback.call(channel, message) }
        listeners.size
      end
      
      def subscribe(channel, &block)
        @pubsub_listeners[channel] ||= []
        @pubsub_listeners[channel] << block
      end
      
      def ping
        "PONG"
      end
      
      def method_missing(method, *args, &block)
        Rails.logger.debug "RedisMock: #{method} called with #{args.inspect}"
        nil
      end
    end
    
    $redis = RedisMock.new
  end
else
  # Production and test environments with connection pooling
  pool_size = ENV.fetch('REDIS_POOL_SIZE', 25).to_i
  
  $redis_pool = ConnectionPool.new(size: pool_size, timeout: 5) do
    Redis.new(redis_options)
  end
  
  # For backward compatibility, create a simple Redis connection
  $redis = Redis.new(redis_options)
  
  Rails.logger.info "🔧 Redis: Configured with connection pool (size: #{pool_size})"
end 

# Configure Rails cache to use Redis with connection pool
Rails.application.configure do
  if defined?($redis_pool)
    config.cache_store = :redis_cache_store, {
      pool: $redis_pool,
      expires_in: 1.hour,
      namespace: "creatorhub_#{Rails.env}",
      compress: true,
      pool_size: ENV.fetch('REDIS_POOL_SIZE', 25).to_i,
      pool_timeout: 5
    }
  else
    # Fallback to memory store if Redis is not available
    config.cache_store = :memory_store, { size: 32.megabytes }
  end
end