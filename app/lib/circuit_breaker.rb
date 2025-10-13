# frozen_string_literal: true

# CircuitBreaker - Redis-backed breaker keyed by string, e.g. "user:123:endpoint:analytics"
# Purpose: Prevent cascading failures by opening circuit after repeated errors
module CircuitBreaker
  module_function

  # threshold: failures to trip; cooldown: seconds before allowing again
  def with(key:, threshold: 5, cooldown: 300)
    store = breaker_store
    now = Time.now.to_i
    open_until = store.get(open_key(key)).to_i
    if open_until > now
      raise "CircuitOpen:#{key}"
    end
    begin
      result = yield
      store.del(fail_key(key))
      result
    rescue => e
      fails = store.incr(fail_key(key)).to_i
      if fails >= threshold
        store.setex(open_key(key), cooldown, now + cooldown)
      end
      raise e
    end
  end

  def breaker_store
    if defined?(Redis) && Redis.respond_to?(:current) && Redis.current
      Redis.current
    else
      # Fallback to Rails.cache for environments without Redis.current
      Rails.cache
    end
  end

  def fail_key(key) = "cb:fail:#{key}"
  def open_key(key) = "cb:open:#{key}"
end

