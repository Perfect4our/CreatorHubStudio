# Unified Analytics Cache Service
# Replaces multiple caching layers (ReadyCache, CacheKeys, direct Rails.cache usage)
# Provides single Redis-backed cache with consistent TTL and invalidation
class AnalyticsCache
  # Cache TTL configurations
  DEFAULT_TTL = 1.hour
  KPI_TTL = 15.minutes
  CHART_TTL = 30.minutes
  VIDEO_TTL = 2.hours
  
  # Cache key prefixes
  PREFIX = 'analytics'
  
  class << self
    # Fetch data with unified caching strategy
    # @param key_type [Symbol] Type of cache key (:kpi, :chart, :videos, :insights)
    # @param user_id [Integer] User ID for scoping
    # @param scope_params [Hash] Additional scope parameters
    # @param ttl [ActiveSupport::Duration] Cache expiration time
    # @param &block [Proc] Block that computes the data
    # @return [Hash] Cached or computed data
    def fetch(key_type, user_id, scope_params = {}, ttl: nil, &block)
      cache_key = build_key(key_type, user_id, scope_params)
      ttl ||= default_ttl_for(key_type)
      
      Rails.logger.info "[AnalyticsCache] 🔍 Fetching #{key_type} for user #{user_id}"
      Rails.logger.debug "[AnalyticsCache] Cache key: #{cache_key}"
      
      # Try cache first
      cached_data = Rails.cache.read(cache_key)
      
      if cached_data
        Rails.logger.info "[AnalyticsCache] ✅ Cache hit for #{key_type}"
        return add_cache_metadata(cached_data, :cached)
      end
      
      Rails.logger.info "[AnalyticsCache] ❌ Cache miss for #{key_type}, computing fresh data"
      
      # Compute fresh data
      begin
        fresh_data = yield
        
        # Only cache if data is ready (has meaningful content)
        if ready_to_cache?(fresh_data, key_type)
          Rails.logger.info "[AnalyticsCache] 💾 Caching #{key_type} data (TTL: #{ttl})"
          Rails.cache.write(cache_key, fresh_data, expires_in: ttl)
        else
          Rails.logger.info "[AnalyticsCache] 🚫 Skipping cache for #{key_type} (not ready)"
        end
        
        add_cache_metadata(fresh_data, :fresh)
        
      rescue => e
        Rails.logger.error "[AnalyticsCache] ❌ Error computing #{key_type}: #{e.message}"
        # Return loading state on error
        {
          success: false,
          loading: true,
          ready: false,
          error: e.message,
          timestamp: Time.current.iso8601
        }
      end
    end
    
    # Invalidate cache for specific user and data type
    # @param key_type [Symbol] Type of cache key to invalidate
    # @param user_id [Integer] User ID
    # @param scope_params [Hash] Scope parameters (optional)
    def invalidate(key_type, user_id, scope_params = {})
      if scope_params.empty?
        # Invalidate all cache entries for this user and key type
        pattern = "#{PREFIX}:#{key_type}:#{user_id}:*"
        Rails.cache.delete_matched(pattern)
        Rails.logger.info "[AnalyticsCache] 🧹 Invalidated all #{key_type} cache for user #{user_id}"
      else
        # Invalidate specific cache entry
        cache_key = build_key(key_type, user_id, scope_params)
        Rails.cache.delete(cache_key)
        Rails.logger.info "[AnalyticsCache] 🧹 Invalidated specific #{key_type} cache: #{cache_key}"
      end
    end
    
    # Invalidate all cache entries for a user
    # @param user_id [Integer] User ID
    def invalidate_user_cache(user_id)
      pattern = "#{PREFIX}:*:#{user_id}:*"
      Rails.cache.delete_matched(pattern)
      Rails.logger.info "[AnalyticsCache] 🧹 Invalidated ALL cache for user #{user_id}"
    end
    
    # Warm cache with pre-computed data
    # @param key_type [Symbol] Type of cache key
    # @param user_id [Integer] User ID
    # @param scope_params [Hash] Scope parameters
    # @param data [Hash] Pre-computed data to cache
    # @param ttl [ActiveSupport::Duration] Cache expiration time
    def warm(key_type, user_id, scope_params, data, ttl: nil)
      return unless ready_to_cache?(data, key_type)
      
      cache_key = build_key(key_type, user_id, scope_params)
      ttl ||= default_ttl_for(key_type)
      
      Rails.cache.write(cache_key, data, expires_in: ttl)
      Rails.logger.info "[AnalyticsCache] 🔥 Warmed #{key_type} cache for user #{user_id}"
    end
    
    # Check if data is ready to be cached
    # @param data [Hash] Data to check
    # @param key_type [Symbol] Type of data
    # @return [Boolean] True if data should be cached
    def ready_to_cache?(data, key_type)
      return false unless data.is_a?(Hash)
      return false if data[:loading] == true
      return false if data[:ready] == false
      
      case key_type
      when :kpi
        # KPI data is ready if it has meaningful metrics
        kpis = data[:kpis] || data[:kpi] || {}
        has_views = kpis.dig(:views, :value).to_i > 0
        has_subs = kpis.dig(:subscribers, :value).to_i.abs > 0
        has_revenue = kpis.dig(:revenue, :value).to_f > 0
        has_views || has_subs || has_revenue
        
      when :chart
        # Chart data is ready if it has data points with values
        chart_data = data[:chart_data] || data[:data] || []
        chart_data.is_a?(Array) && chart_data.any? { |point| 
          (point[:views] || point['views']).to_i > 0 
        }
        
      when :videos
        # Video data is ready if it has videos
        videos = data[:videos] || []
        videos.is_a?(Array) && videos.any?
        
      when :insights
        # Insights are ready if they exist
        data[:insights].present? || data[:data].present?
        
      else
        # Default: ready if success is true and not explicitly loading
        data[:success] == true && data[:loading] != true
      end
    end
    
    # Get cache statistics for monitoring
    # @param user_id [Integer] User ID (optional)
    # @return [Hash] Cache statistics
    def stats(user_id = nil)
      pattern = user_id ? "#{PREFIX}:*:#{user_id}:*" : "#{PREFIX}:*"
      
      # This is a simplified implementation - in production you'd want
      # more sophisticated Redis-based cache statistics
      {
        pattern: pattern,
        timestamp: Time.current.iso8601,
        note: "Cache stats require Redis SCAN implementation"
      }
    end
    
    private
    
    # Build cache key with consistent format
    # @param key_type [Symbol] Type of cache key
    # @param user_id [Integer] User ID
    # @param scope_params [Hash] Scope parameters
    # @return [String] Cache key
    def build_key(key_type, user_id, scope_params)
      # Create deterministic scope hash
      scope_hash = if scope_params.empty?
        'default'
      else
        # Sort keys for deterministic hashing
        sorted_params = scope_params.sort.to_h
        Digest::SHA1.hexdigest(sorted_params.to_json)[0..8] # Short hash
      end
      
      "#{PREFIX}:#{key_type}:#{user_id}:#{scope_hash}"
    end
    
    # Get default TTL for cache key type
    # @param key_type [Symbol] Type of cache key
    # @return [ActiveSupport::Duration] TTL duration
    def default_ttl_for(key_type)
      case key_type
      when :kpi then KPI_TTL
      when :chart then CHART_TTL
      when :videos then VIDEO_TTL
      when :insights then DEFAULT_TTL
      else DEFAULT_TTL
      end
    end
    
    # Add cache metadata to response
    # @param data [Hash] Data to enhance
    # @param cache_status [Symbol] Cache status (:cached, :fresh)
    # @return [Hash] Enhanced data with cache metadata
    def add_cache_metadata(data, cache_status)
      return data unless data.is_a?(Hash)
      
      data.merge(
        cache_status: cache_status,
        cached_at: cache_status == :cached ? Time.current.iso8601 : nil,
        computed_at: cache_status == :fresh ? Time.current.iso8601 : nil
      )
    end
  end
end
