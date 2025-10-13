#
# ReadyCache service for versioned, ready-only caching
# Only caches data when it's confirmed to be "ready" (has real signal)
#
class ReadyCache
  class NotReady < StandardError; end

  # Fetch data with read-through caching, only writing when data is ready
  # @param key [String] Cache key
  # @param expires_in [ActiveSupport::Duration] Cache expiration time
  # @param &block [Proc] Block that computes the data and returns payload
  # @return [Hash] Payload with success/loading/ready status
  def self.fetch(key, expires_in: 15.minutes, &block)
    Rails.logger.info "[ReadyCache] 🔍 Checking cache for key: #{key}"

    # Try to read from cache first
    cached_payload = Rails.cache.read(key)

    if cached_payload
      Rails.logger.info "[ReadyCache] ✅ Cache hit for key: #{key}"
      return cached_payload
    end

    Rails.logger.info "[ReadyCache] ❌ Cache miss for key: #{key}"

    # Compute fresh data
    begin
      payload = yield

      # Only cache if data is ready
      if ready?(payload)
        Rails.logger.info "[ReadyCache] 💾 Writing ready data to cache: #{key}"
        Rails.cache.write(key, payload, expires_in: expires_in)
        payload
      else
        Rails.logger.info "[ReadyCache] 🚫 Refused to cache (not ready): #{key}"
        payload
      end
    rescue NotReady => e
      Rails.logger.info "[ReadyCache] 🚫 Data not ready, returning loading state: #{key}"
      # Return loading state without caching
      {
        success: true,
        loading: true,
        ready: false
      }
    end
  end

  # Check if payload data is ready to be cached
  # @param payload [Hash] Data payload to check
  # @return [Boolean] True if data should be cached
  def self.ready?(payload)
    return false unless payload.is_a?(Hash)

    # Extract key metrics from payload
    views = extract_metric(payload, :views)
    subscribers = extract_metric(payload, :subscribers)
    revenue = extract_metric(payload, :revenue)

    # Data is ready if it has real signal (non-zero values)
    has_signal = (views && views > 0) ||
                 (subscribers && subscribers.abs > 0) ||
                 (revenue && revenue > 0)

    if has_signal
      Rails.logger.debug "[ReadyCache] ✅ Data ready for caching (views: #{views}, subs: #{subscribers}, rev: #{revenue})"
      true
    else
      Rails.logger.debug "[ReadyCache] 🚫 Data not ready for caching (no signal detected)"
      false
    end
  end

  # Extract metric value from various payload structures
  # @param payload [Hash] Payload data
  # @param metric [Symbol] Metric name to extract
  # @return [Numeric, nil] Metric value or nil if not found
  def self.extract_metric(payload, metric)
    # Check direct metric access
    return payload[metric] if payload.key?(metric)

    # Check nested structures (e.g., kpis.views.value)
    if payload[:kpis].is_a?(Hash) && payload[:kpis][metric].is_a?(Hash)
      return payload[:kpis][metric][:value]
    end

    # Check arrays (e.g., chart data)
    if payload[:data].is_a?(Array)
      total = payload[:data].sum { |point| point[metric] || point[metric.to_s] || 0 }
      return total if total > 0
    end

    nil
  end

  # Force clear cache for specific patterns
  # @param pattern [String] Cache key pattern to clear
  def self.clear(pattern)
    Rails.logger.info "[ReadyCache] 🧹 Clearing cache pattern: #{pattern}"
    Rails.cache.delete_matched(pattern)
  end

  # Clear all cache entries for a user
  # @param user_id [Integer] User ID
  def self.clear_user_cache(user_id)
    patterns = [
      "kpi:*#{user_id}*",
      "chart:*#{user_id}*",
      "top_videos:*#{user_id}*",
      "live_subscribers:*#{user_id}*",
      "platform_insights:*#{user_id}*"
    ]

    patterns.each { |pattern| clear(pattern) }
    Rails.logger.info "[ReadyCache] 🧹 Cleared all cache for user #{user_id}"
  end

  # Mark data as not ready (raises NotReady exception)
  # Use this in compute blocks when data isn't ready for caching
  def self.not_ready!(message = "Data not ready for caching")
    Rails.logger.debug "[ReadyCache] 🚫 #{message}"
    raise NotReady.new(message)
  end
end
