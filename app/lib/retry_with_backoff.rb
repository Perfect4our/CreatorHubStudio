# frozen_string_literal: true

# RetryWithBackoff - exponential backoff with jitter for resilient API calls
module RetryWithBackoff
  module_function

  # Yields attempt number starting at 1. Retries on the exceptions you rescue inside the block.
  def call(max_attempts: 6, base: 1.0, cap: 60.0, jitter: true)
    attempt = 0
    begin
      attempt += 1
      return yield(attempt)
    rescue => e
      raise e if attempt >= max_attempts
      delay = [base * (2 ** (attempt - 1)), cap].min
      if jitter
        jitter_amt = delay * 0.2
        delay = delay + (rand * 2 * jitter_amt - jitter_amt)
      end
      sleep(delay)
      retry
    end
  end
end

