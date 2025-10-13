class AiChatOptimizationService
  CACHE_EXPIRY = 4.hours
  MAX_TOKENS = 1000 # Reduced from 1500 to save costs
  TEMPERATURE = 0.6 # Reduced from 0.7 for more consistent responses
  
  attr_reader :user, :cache_key_prefix

  def initialize(user)
    @user = user
    @cache_key_prefix = "ai_chat_#{user.id}"
  end

  # Optimized API call with caching and token management
  def optimized_openai_call(prompt_type, content, profile = nil)
    # Generate cache key based on content hash and user context
    cache_key = generate_cache_key(prompt_type, content, profile)
    content_hash = Digest::MD5.hexdigest(content.to_s)
    
    # Try to get cached response first from database
    cached_response = AiCacheEntry.find_cached_response(@user, cache_key)
    if cached_response.present?
      return cached_response
    end

    # Optimize prompt before sending to API
    optimized_prompt = optimize_prompt(prompt_type, content)
    
    # Make API call with optimized parameters
    response, token_count, cost_estimate = make_optimized_api_call(optimized_prompt)
    
    # Cache the response in database
    AiCacheEntry.store_response(
      @user, 
      cache_key, 
      prompt_type, 
      content_hash, 
      response, 
      token_count, 
      cost_estimate, 
      CACHE_EXPIRY
    )
    
    response
  end

  # Batch process multiple insights to reduce API calls
  def batch_process_insights(insight_requests)
    # Group related requests
    grouped_requests = group_related_requests(insight_requests)
    
    responses = {}
    
    grouped_requests.each do |group_type, requests|
      # Create a single comprehensive prompt for the group
      batch_prompt = create_batch_prompt(group_type, requests)
      
      # Make single API call for the group
      batch_response = optimized_openai_call("batch_#{group_type}", batch_prompt)
      
      # Parse and distribute responses
      parsed_responses = parse_batch_response(batch_response, requests)
      responses.merge!(parsed_responses)
    end
    
    responses
  end

  # Preprocess user data to create structured summaries
  def create_data_summary(user, date_range = 28)
    cache_key = "#{@cache_key_prefix}_data_summary_#{date_range}"
    
    cached_summary = Rails.cache.read(cache_key)
    return cached_summary if cached_summary.present?
    
    # Get comprehensive insights
    insights_service = AiYoutubeInsightsService.new(user, date_range)
    comprehensive_data = insights_service.get_comprehensive_insights
    
    # Create optimized summary for AI prompts
    summary = create_optimized_summary(comprehensive_data)
    
    # Cache the summary
    Rails.cache.write(cache_key, summary, expires_in: 2.hours)
    
    summary
  end

  # Check if similar question was asked recently
  def find_similar_cached_response(question, similarity_threshold = 0.8)
    # Simple keyword-based similarity for now
    # In production, you might use vector embeddings for better similarity
    question_keywords = extract_keywords(question.downcase)
    
    # Search recent cache entries
    recent_cache_keys = get_recent_cache_keys
    
    recent_cache_keys.each do |cache_key|
      cached_data = Rails.cache.read(cache_key)
      next unless cached_data.is_a?(Hash) && cached_data[:original_question]
      
      cached_keywords = extract_keywords(cached_data[:original_question].downcase)
      similarity = calculate_keyword_similarity(question_keywords, cached_keywords)
      
      if similarity >= similarity_threshold
        Rails.logger.info "[AI Chat] 🔄 Found similar cached response (#{similarity.round(2)} similarity)"
        return cached_data[:response]
      end
    end
    
    nil
  end

  # Optimize prompts to reduce token usage
  def optimize_prompt(prompt_type, content)
    case prompt_type
    when 'coaching'
      optimize_coaching_prompt(content)
    when 'analytics'
      optimize_analytics_prompt(content)
    when 'prediction'
      optimize_prediction_prompt(content)
    when 'comparison'
      optimize_comparison_prompt(content)
    else
      optimize_general_prompt(content)
    end
  end

  # Track API usage and costs
  def track_api_usage(prompt_type, token_count, cost_estimate)
    usage_data = {
      user_id: @user.id,
      prompt_type: prompt_type,
      token_count: token_count,
      cost_estimate: cost_estimate,
      timestamp: Time.current
    }
    
    # Store in cache for recent tracking
    usage_key = "#{@cache_key_prefix}_usage_#{Date.current}"
    daily_usage = Rails.cache.read(usage_key) || []
    daily_usage << usage_data
    Rails.cache.write(usage_key, daily_usage, expires_in: 24.hours)
    
    # Log for monitoring
    Rails.logger.info "[AI Chat] 💰 API Usage: #{prompt_type} - #{token_count} tokens (~$#{cost_estimate})"
  end

  # Get usage statistics for cost monitoring
  def get_usage_stats(days = 7)
    # Get database cache statistics
    cache_stats = AiCacheEntry.usage_stats(@user, days)
    
    # Also get in-memory cache usage for current session
    total_tokens = 0
    total_cost = 0
    usage_by_type = {}
    
    days.times do |i|
      date = i.days.ago.to_date
      usage_key = "#{@cache_key_prefix}_usage_#{date}"
      daily_usage = Rails.cache.read(usage_key) || []
      
      daily_usage.each do |usage|
        total_tokens += usage[:token_count]
        total_cost += usage[:cost_estimate]
        
        usage_by_type[usage[:prompt_type]] ||= { tokens: 0, cost: 0, count: 0 }
        usage_by_type[usage[:prompt_type]][:tokens] += usage[:token_count]
        usage_by_type[usage[:prompt_type]][:cost] += usage[:cost_estimate]
        usage_by_type[usage[:prompt_type]][:count] += 1
      end
    end
    
    {
      total_tokens: total_tokens + cache_stats[:total_tokens_saved],
      total_cost: (total_cost + cache_stats[:total_cost_saved]).round(4),
      usage_by_type: merge_usage_stats(usage_by_type, cache_stats[:by_type]),
      period_days: days,
      cache_stats: cache_stats
    }
  end

  private

  def generate_cache_key(prompt_type, content, profile)
    content_hash = Digest::MD5.hexdigest(content.to_s)
    profile_hash = profile ? Digest::MD5.hexdigest(profile.id.to_s + profile.updated_at.to_s) : 'no_profile'
    
    "#{@cache_key_prefix}_#{prompt_type}_#{content_hash}_#{profile_hash}"
  end

  def make_optimized_api_call(prompt)
    require 'net/http'
    require 'json'
    
    api_key = Rails.application.credentials.dig(:openai, :api_key) || ENV['OPENAI_API_KEY']
    
    uri = URI('https://api.openai.com/v1/chat/completions')
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    
    request = Net::HTTP::Post.new(uri)
    request['Authorization'] = "Bearer #{api_key}"
    request['Content-Type'] = 'application/json'
    
    # Optimized request parameters
    request.body = {
      model: 'gpt-4o-mini', # Use mini model for cost savings where appropriate
      messages: [{ role: 'user', content: prompt }],
      max_tokens: MAX_TOKENS,
      temperature: TEMPERATURE,
      presence_penalty: 0.1, # Reduce repetition
      frequency_penalty: 0.1  # Encourage diverse responses
    }.to_json
    
    response = http.request(request)
    data = JSON.parse(response.body)
    
    if response.code == '200'
      content = data.dig('choices', 0, 'message', 'content')
      
      # Track usage
      token_count = data.dig('usage', 'total_tokens') || 0
      cost_estimate = estimate_cost(token_count)
      track_api_usage('optimized', token_count, cost_estimate)
      
      [content, token_count, cost_estimate]
    else
      raise "OpenAI API error: #{data.dig('error', 'message') || 'Unknown error'}"
    end
  end

  def estimate_cost(token_count)
    # GPT-4o-mini pricing (approximate)
    cost_per_1k_tokens = 0.00015 # $0.15 per 1K tokens
    (token_count / 1000.0) * cost_per_1k_tokens
  end

  def group_related_requests(requests)
    grouped = {
      'performance' => [],
      'content' => [],
      'growth' => [],
      'optimization' => []
    }
    
    requests.each do |request|
      case request[:type]
      when 'coaching', 'analytics'
        grouped['performance'] << request
      when 'video_prediction', 'video_comparison'
        grouped['content'] << request
      when 'trending', 'growth_analysis'
        grouped['growth'] << request
      else
        grouped['optimization'] << request
      end
    end
    
    # Remove empty groups
    grouped.reject { |_, reqs| reqs.empty? }
  end

  def create_batch_prompt(group_type, requests)
    base_prompt = get_base_prompt(group_type)
    
    combined_requests = requests.map.with_index do |req, index|
      "Request #{index + 1}: #{req[:content]}"
    end.join("\n\n")
    
    "#{base_prompt}\n\nPlease address the following requests:\n\n#{combined_requests}\n\nProvide numbered responses corresponding to each request."
  end

  def get_base_prompt(group_type)
    case group_type
    when 'performance'
      "You are a YouTube analytics expert providing performance insights."
    when 'content'
      "You are a content strategy expert analyzing video performance and predictions."
    when 'growth'
      "You are a growth specialist analyzing trends and opportunities."
    when 'optimization'
      "You are an optimization expert providing actionable recommendations."
    else
      "You are a YouTube growth expert providing strategic guidance."
    end
  end

  def parse_batch_response(response, requests)
    # Simple parsing - in production you might want more sophisticated parsing
    response_sections = response.split(/(?:^|\n)(?:Response\s+)?(\d+)[:.]?\s*/).reject(&:blank?)
    
    parsed = {}
    
    requests.each_with_index do |request, index|
      response_index = (index + 1) * 2 - 1 # Account for split pattern
      if response_sections[response_index]
        parsed[request[:id]] = response_sections[response_index].strip
      end
    end
    
    parsed
  end

  def create_optimized_summary(comprehensive_data)
    return "No data available" if comprehensive_data[:status] == 'no_data'
    
    # Extract only the most important data points to reduce prompt size
    summary = {}
    
    if comprehensive_data[:channel_performance]
      perf = comprehensive_data[:channel_performance][:overview] || {}
      summary[:performance] = {
        views: perf[:total_views],
        subs: perf[:total_subscribers_gained],
        growth: perf[:view_growth_rate]
      }
    end
    
    if comprehensive_data[:content_analysis]
      content = comprehensive_data[:content_analysis][:video_performance] || {}
      summary[:content] = {
        videos: content[:total_videos],
        avg_views: content[:average_views_per_video],
        top_video: content[:top_performing_videos]&.first&.dig(:title)&.truncate(30)
      }
    end
    
    summary[:data_quality] = comprehensive_data.dig(:metadata, :data_quality)
    summary[:date_range] = comprehensive_data.dig(:metadata, :date_range)
    
    summary
  end

  def extract_keywords(text)
    # Simple keyword extraction
    stop_words = %w[the and or but for with how what where when why who which]
    words = text.downcase.split(/\W+/).reject { |w| w.length < 3 || stop_words.include?(w) }
    words.uniq
  end

  def calculate_keyword_similarity(keywords1, keywords2)
    return 0 if keywords1.empty? || keywords2.empty?
    
    intersection = keywords1 & keywords2
    union = keywords1 | keywords2
    
    intersection.length.to_f / union.length
  end

  def get_recent_cache_keys
    # In production, you might maintain a separate index of cache keys
    # For now, return a placeholder
    []
  end

  def optimize_coaching_prompt(content)
    # Remove redundant information and focus on key data points
    optimized = content.gsub(/\n\s*\n/, "\n") # Remove extra newlines
    optimized = optimized.truncate(2000) # Limit prompt length
    
    "Provide concise coaching insights based on:\n#{optimized}\n\nFocus on top 3 actionable recommendations."
  end

  def optimize_analytics_prompt(content)
    optimized = content.gsub(/\n\s*\n/, "\n")
    optimized = optimized.truncate(1800)
    
    "Analyze key metrics and provide insights:\n#{optimized}\n\nHighlight main trends and 3 optimization opportunities."
  end

  def optimize_prediction_prompt(content)
    optimized = content.gsub(/\n\s*\n/, "\n")
    optimized = optimized.truncate(1500)
    
    "Predict performance based on:\n#{optimized}\n\nProvide specific predictions with confidence levels."
  end

  def optimize_comparison_prompt(content)
    optimized = content.gsub(/\n\s*\n/, "\n")
    optimized = optimized.truncate(1600)
    
    "Compare performance and identify patterns:\n#{optimized}\n\nFocus on key differences and success factors."
  end

  def optimize_general_prompt(content)
    optimized = content.gsub(/\n\s*\n/, "\n")
    optimized = optimized.truncate(1700)
    
    "Provide strategic guidance:\n#{optimized}\n\nBe concise and actionable."
  end

  def merge_usage_stats(session_stats, cache_stats)
    merged = session_stats.dup
    
    cache_stats.each do |type, stats|
      if merged[type]
        merged[type][:tokens] += stats[:tokens_saved] || 0
        merged[type][:cost] += stats[:cost_saved] || 0
        merged[type][:count] += stats[:hits] || 0
      else
        merged[type] = {
          tokens: stats[:tokens_saved] || 0,
          cost: stats[:cost_saved] || 0,
          count: stats[:hits] || 0
        }
      end
    end
    
    merged
  end
end
