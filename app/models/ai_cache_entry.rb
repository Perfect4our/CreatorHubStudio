class AiCacheEntry < ApplicationRecord
  belongs_to :user

  validates :key_hash, presence: true, uniqueness: { scope: :user_id }
  validates :prompt_type, presence: true
  validates :prompt_content_hash, presence: true
  validates :response_content, presence: true

  scope :active, -> { where('expires_at IS NULL OR expires_at > ?', Time.current) }
  scope :expired, -> { where('expires_at <= ?', Time.current) }
  scope :by_prompt_type, ->(type) { where(prompt_type: type) }
  scope :recent, -> { order(last_accessed_at: :desc) }

  # Class methods for cache management
  class << self
    def find_cached_response(user, cache_key)
      entry = active.find_by(user: user, key_hash: cache_key)
      
      if entry
        entry.increment_hit_count!
        Rails.logger.info "[AI Cache] 📖 Cache hit for key: #{cache_key.truncate(50)}"
        entry.response_content
      else
        nil
      end
    end

    def store_response(user, cache_key, prompt_type, content_hash, response, token_count = 0, cost_estimate = 0.0, expires_in = 4.hours)
      expires_at = expires_in ? Time.current + expires_in : nil
      
      entry = find_or_initialize_by(user: user, key_hash: cache_key)
      entry.assign_attributes(
        prompt_type: prompt_type,
        prompt_content_hash: content_hash,
        response_content: response,
        token_count: token_count,
        cost_estimate: cost_estimate,
        expires_at: expires_at,
        last_accessed_at: Time.current,
        hit_count: entry.persisted? ? entry.hit_count : 0
      )
      
      if entry.save
        Rails.logger.info "[AI Cache] 💾 Stored response for key: #{cache_key.truncate(50)} (expires: #{expires_at})"
        true
      else
        Rails.logger.error "[AI Cache] ❌ Failed to store response: #{entry.errors.full_messages.join(', ')}"
        false
      end
    end

    def cleanup_expired
      expired_count = expired.count
      expired.delete_all
      Rails.logger.info "[AI Cache] 🧹 Cleaned up #{expired_count} expired entries" if expired_count > 0
      expired_count
    end

    def usage_stats(user, days = 7)
      start_date = days.days.ago
      entries = where(user: user).where('created_at >= ?', start_date)
      
      {
        total_entries: entries.count,
        total_hits: entries.sum(:hit_count),
        total_tokens_saved: entries.sum { |e| e.hit_count * e.token_count },
        total_cost_saved: entries.sum { |e| e.hit_count * e.cost_estimate },
        by_type: entries.group(:prompt_type).group_by(&:prompt_type).transform_values do |type_entries|
          {
            count: type_entries.count,
            hits: type_entries.sum(&:hit_count),
            tokens_saved: type_entries.sum { |e| e.hit_count * e.token_count },
            cost_saved: type_entries.sum { |e| e.hit_count * e.cost_estimate }
          }
        end,
        cache_efficiency: calculate_cache_efficiency(entries)
      }
    end

    def find_similar_entries(user, prompt_type, content_keywords, similarity_threshold = 0.7)
      # Simple keyword-based similarity matching
      # In production, you might want to use vector embeddings for better similarity
      candidates = active
        .where(user: user, prompt_type: prompt_type)
        .order(last_accessed_at: :desc)
        .limit(20)

      similar_entries = candidates.select do |entry|
        similarity = calculate_content_similarity(content_keywords, entry.prompt_content_hash)
        similarity >= similarity_threshold
      end

      similar_entries.first(3) # Return top 3 similar entries
    end

    private

    def calculate_cache_efficiency(entries)
      return 0.0 if entries.empty?
      
      total_possible_hits = entries.sum { |e| e.hit_count + 1 } # +1 for initial storage
      actual_hits = entries.sum(&:hit_count)
      
      return 0.0 if total_possible_hits == 0
      (actual_hits.to_f / total_possible_hits * 100).round(2)
    end

    def calculate_content_similarity(keywords1, content_hash2)
      # Simple keyword extraction and comparison
      # This is a simplified implementation
      return 0.0 if keywords1.empty? || content_hash2.blank?
      
      # In a real implementation, you'd extract keywords from content_hash2
      # and compare them using proper similarity algorithms
      keywords1.any? { |keyword| content_hash2.downcase.include?(keyword.downcase) } ? 0.8 : 0.0
    end
  end

  # Instance methods
  def increment_hit_count!
    increment!(:hit_count)
    touch(:last_accessed_at)
  end

  def expired?
    expires_at && expires_at <= Time.current
  end

  def active?
    !expired?
  end

  def efficiency_score
    return 0.0 if hit_count == 0
    
    # Calculate efficiency based on hits vs age
    age_days = (Time.current - created_at) / 1.day
    return 0.0 if age_days == 0
    
    (hit_count / age_days).round(2)
  end

  def cost_savings
    hit_count * cost_estimate
  end

  def token_savings
    hit_count * token_count
  end
end
