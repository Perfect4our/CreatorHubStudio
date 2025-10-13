#
# CacheKeys service for generating versioned cache keys
# Provides stable, deterministic cache keys that include version and scope information
#
class CacheKeys
  # Generate a scope hash for cache keys based on subscription IDs and period
  # @param subscription_ids [Array<Integer>] Array of subscription IDs
  # @param period [String] Time period (e.g., 'last_28', 'last_7')
  # @return [String] SHA1 digest of the scope
  def self.scope_hash(subscription_ids, period)
    scope_data = {
      subscription_ids: subscription_ids.sort, # Sort for deterministic hashing
      period: period
    }

    Digest::SHA1.hexdigest(scope_data.to_json)
  end

  # Generate cache key for KPI summary data
  # @param cache_version [Integer] Current cache version
  # @param scope_hash [String] Scope hash from scope_hash method
  # @return [String] Cache key for KPI data
  def self.kpi(cache_version, scope_hash)
    "kpi:v#{cache_version}:#{scope_hash}"
  end

  # Generate cache key for chart data
  # @param cache_version [Integer] Current cache version
  # @param scope_hash [String] Scope hash from scope_hash method
  # @param metric [String] Chart metric (e.g., 'views', 'subscribers')
  # @return [String] Cache key for chart data
  def self.chart(cache_version, scope_hash, metric = "views")
    "chart:v#{cache_version}:#{metric}:#{scope_hash}"
  end

  # Generate cache key for top videos data
  # @param cache_version [Integer] Current cache version
  # @param scope_hash [String] Scope hash from scope_hash method
  # @return [String] Cache key for top videos data
  def self.top_videos(cache_version, scope_hash)
    "top_videos:v#{cache_version}:#{scope_hash}"
  end

  # Generate cache key for live subscriber data
  # @param cache_version [Integer] Current cache version
  # @param scope_hash [String] Scope hash from scope_hash method
  # @return [String] Cache key for live subscriber data
  def self.live_subscribers(cache_version, scope_hash)
    "live_subscribers:v#{cache_version}:#{scope_hash}"
  end

  # Generate cache key for platform insights data
  # @param cache_version [Integer] Current cache version
  # @param scope_hash [String] Scope hash from scope_hash method
  # @return [String] Cache key for platform insights data
  def self.platform_insights(cache_version, scope_hash)
    "platform_insights:v#{cache_version}:#{scope_hash}"
  end

  # Get current cache version for a set of subscriptions
  # @param subscriptions [Array<Subscription>] Array of subscription objects
  # @return [Integer] Maximum cache version among subscriptions
  def self.current_version(subscriptions)
    return 1 if subscriptions.empty?
    subscriptions.map(&:cache_version).max
  end

  # Check if cache should be invalidated based on version mismatch
  # @param cached_version [Integer] Version stored in cache
  # @param current_version [Integer] Current version from subscriptions
  # @return [Boolean] True if cache is invalid
  def self.cache_invalid?(cached_version, current_version)
    cached_version != current_version
  end
end
