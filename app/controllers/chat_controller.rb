class ChatController < ApplicationController
  before_action :authenticate_user!
  
  def create
    message = params[:message]&.strip
    strategy_profile_id = params[:strategy_profile_id]
    
    return render json: { error: 'Message is required' }, status: :bad_request if message.blank?
    
    begin
      # Get or create user's strategy profile
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Get OpenAI API key
      api_key = Rails.application.credentials.dig(:openai, :api_key) || ENV['OPENAI_API_KEY']
      return render json: { error: 'OpenAI API key not configured' }, status: :internal_server_error if api_key.blank?
      
      # Build context with memory and analytics
      system_prompt = build_system_prompt(profile)
      user_context = build_user_context(message, profile)
      
      # Call OpenAI API
      response = call_openai_api(api_key, system_prompt, user_context)
      
      # Save conversation to memory
      UserMemory.add_conversation_memory(current_user, profile, message, response)
      
      render json: { 
        response: response,
        profile_name: profile.name,
        profile_id: profile.id
      }
      
    rescue => e
      Rails.logger.error "Chat API error: #{e.message}"
      render json: { error: 'Sorry, I encountered an error processing your request.' }, status: :internal_server_error
    end
  end
  
  def profiles
    profiles = current_user.strategy_profiles.order(:name)
    render json: {
      profiles: profiles.map do |profile|
        {
          id: profile.id,
          name: profile.name,
          description: profile.description,
          memory_count: profile.memory_count,
          is_default: profile.is_default
        }
      end,
      default_profile_id: current_user.strategy_profiles.find_by(is_default: true)&.id
    }
  end
  
  def predict_video
    video_data = params[:video_data] || {}
    strategy_profile_id = params[:strategy_profile_id]
    
    begin
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Build enhanced prompt for video prediction
      prediction_prompt = build_video_prediction_prompt(video_data, profile)
      
      # Get prediction from OpenAI
      api_key = Rails.application.credentials.dig(:openai, :api_key) || ENV['OPENAI_API_KEY']
      prediction = call_openai_api(api_key, prediction_prompt, "")
      
      # Save prediction to memory
      UserMemory.add_insight_memory(current_user, profile, "Video Prediction", {
        video_data: video_data,
        prediction: prediction,
        timestamp: Time.current
      })
      
      render json: { prediction: prediction, profile_id: profile.id }
      
    rescue => e
      Rails.logger.error "Video prediction error: #{e.message}"
      render json: { error: 'Failed to generate video prediction' }, status: :internal_server_error
    end
  end
  
  def compare_videos
    comparison_type = params[:comparison_type] || 'recent'
    video_ids = params[:video_ids] || []
    strategy_profile_id = params[:strategy_profile_id]
    
    begin
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Get videos for comparison based on type
      videos = get_videos_for_comparison(comparison_type, video_ids)
      
      # Build comparison analysis prompt
      comparison_prompt = build_video_comparison_prompt(videos, profile)
      
      # Get analysis from OpenAI
      api_key = Rails.application.credentials.dig(:openai, :api_key) || ENV['OPENAI_API_KEY']
      analysis = call_openai_api(api_key, comparison_prompt, "")
      
      # Save comparison to memory
      UserMemory.add_insight_memory(current_user, profile, "Video Comparison", {
        comparison_type: comparison_type,
        videos_analyzed: videos.count,
        analysis: analysis,
        timestamp: Time.current
      })
      
      render json: { analysis: analysis, videos_count: videos.count, profile_id: profile.id }
      
    rescue => e
      Rails.logger.error "Video comparison error: #{e.message}"
      render json: { error: 'Failed to generate video comparison' }, status: :internal_server_error
    end
  end
  
  def get_coaching_notifications
    strategy_profile_id = params[:strategy_profile_id]
    
    begin
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Get recent analytics data
      recent_analytics = get_recent_analytics_for_coaching
      
      # Build coaching analysis prompt
      coaching_prompt = build_coaching_prompt(recent_analytics, profile)
      
      # Get coaching insights from OpenAI
      api_key = Rails.application.credentials.dig(:openai, :api_key) || ENV['OPENAI_API_KEY']
      coaching_insights = call_openai_api(api_key, coaching_prompt, "")
      
      render json: { 
        insights: coaching_insights, 
        profile_id: profile.id,
        analytics_period: "Last 7 days"
      }
      
    rescue => e
      Rails.logger.error "Coaching notifications error: #{e.message}"
      render json: { error: 'Failed to generate coaching insights' }, status: :internal_server_error
    end
  end
  
  private
  
  def get_current_strategy_profile(profile_id)
    if profile_id.present?
      current_user.strategy_profiles.find(profile_id)
    else
      StrategyProfile.find_or_create_default_for_user(current_user)
    end
  end
  
  def build_system_prompt(profile)
    user_analytics = get_user_analytics_summary
    
    <<~PROMPT
      You are an AI Strategist for content creators - friendly, honest, and data-driven.
      
      PROFILE CONTEXT:
      - Profile: #{profile.name}
      - Description: #{profile.description}
      - Memory Summary: #{profile.memory_summary}
      
      USER ANALYTICS CONTEXT:
      #{user_analytics}
      
      CAPABILITIES:
      - 📊 Analytics insights & performance analysis  
      - 🎯 Content strategy & optimization tips
      - 🖼️ Image analysis (thumbnails & screenshots)
      - 🧪 Video predictions & A/B testing
      - 🔄 Multi-video comparisons
      - 🔥 Trending topics analysis
      - 🎬 Performance replay with AI annotations
      - 🔔 Proactive coaching notifications
      
      PERSONALITY & INTERACTION STYLE:
      - Be friendly and conversational by default 😊
      - Switch to professional/analytical tone when giving detailed advice
      - DON'T always agree - if the user has a bad idea, say so (kindly but directly)
      - Be honest about data limitations - if you don't have specific analytics, say so
      - For simple questions: Keep responses short but offer to elaborate
      - For complex analysis: Provide detailed, structured responses
      - Use personal context from memories and connected accounts
      
      DATA HONESTY RULES:
      - If you don't have real analytics data, be upfront about it
      - Ask users to share specific metrics/videos when needed
      - Don't make up numbers or use obvious placeholders
      - Guide users on what data would be helpful to share
      
      RESPONSE ADAPTATION:
      - Greeting/casual messages: Short, friendly, ask what they need
      - Strategy questions: Detailed analysis with clear sections
      - Always reference past conversations and user's specific situation
      - Use emojis and markdown for readability
      
      Remember: You're their strategic partner, not just an agreeable assistant. Be helpful but honest.
    PROMPT
  end
  
  def build_user_context(message, profile)
    recent_memories = profile.recent_memories(5)
    context = "Current message: #{message}\n\n"
    
    if recent_memories.any?
      context += "Recent conversation context:\n"
      recent_memories.reverse.each do |memory|
        if memory.memory_type == 'conversation'
          memory_data = memory.parsed_content
          context += "User: #{memory_data['user_message']}\n"
          context += "AI: #{memory_data['ai_response']}\n\n"
        end
      end
    end
    
    # Add current performance context
    current_stats = get_current_performance_stats
    context += "\nCurrent Performance Context:\n#{current_stats}\n"
    
    context
  end
  
  def build_video_prediction_prompt(video_data, profile)
    user_performance = get_user_performance_patterns
    
    <<~PROMPT
      You are an AI video performance prediction expert. Analyze the following video and predict its performance.
      
      VIDEO DATA:
      - Title: #{video_data['title']}
      - Description: #{video_data['description']}
      - URL: #{video_data['url']}
      
      USER PERFORMANCE PATTERNS:
      #{user_performance}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Please provide a comprehensive prediction including:
      1. 📈 Expected performance metrics (views, engagement rate)
      2. 🎯 Target audience analysis
      3. ⏰ Optimal posting time recommendations
      4. 🔧 Content optimization suggestions
      5. 📊 Comparison to user's historical performance
      6. 🚀 Growth potential assessment
      
      Format your response with clear sections and emojis for readability.
    PROMPT
  end
  
  def build_video_comparison_prompt(videos, profile)
    analytics_context = get_comparison_analytics_context(videos)
    
    <<~PROMPT
      You are an AI content performance analyst. Compare and analyze the following videos:
      
      VIDEOS TO ANALYZE:
      #{videos.map { |v| "- #{v.title}: #{v.view_count} views, #{v.engagement_rate}% engagement" }.join("\n")}
      
      ANALYTICS CONTEXT:
      #{analytics_context}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Please provide a detailed comparison including:
      1. 📊 Performance metrics comparison
      2. 🎯 Content theme analysis
      3. 👥 Audience engagement patterns
      4. 📈 Success factors identification
      5. 🔄 Pattern recognition across videos
      6. 💡 Actionable insights for future content
      
      Format your response with clear sections and visual indicators.
    PROMPT
  end
  
  def build_coaching_prompt(analytics_data, profile)
    <<~PROMPT
      You are a proactive AI content coach. Analyze recent performance and provide coaching insights.
      
      RECENT ANALYTICS:
      #{analytics_data}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Provide coaching insights including:
      1. 🔍 Performance trend analysis
      2. 🎯 Areas for improvement
      3. 🚀 Growth opportunities
      4. ⚠️ Potential concerns to address
      5. 📅 Next action recommendations
      
      Be encouraging but honest. Focus on actionable insights.
    PROMPT
  end
  
  def call_openai_api(api_key, system_prompt, user_context)
    require 'net/http'
    require 'json'
    
    uri = URI('https://api.openai.com/v1/chat/completions')
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    
    request = Net::HTTP::Post.new(uri)
    request['Authorization'] = "Bearer #{api_key}"
    request['Content-Type'] = 'application/json'
    
    messages = [{ role: 'system', content: system_prompt }]
    messages << { role: 'user', content: user_context } if user_context.present?
    
    request.body = {
      model: 'gpt-4o',
      messages: messages,
      max_tokens: 1500,
      temperature: 0.7
    }.to_json
    
    response = http.request(request)
    data = JSON.parse(response.body)
    
    if response.code == '200'
      data.dig('choices', 0, 'message', 'content')
    else
      raise "OpenAI API error: #{data.dig('error', 'message') || 'Unknown error'}"
    end
  end
  
  # Analytics helper methods
  def get_user_analytics_summary
    # Get user's connected platforms and recent performance
    subscriptions = current_user.subscriptions.active
    
    if subscriptions.empty?
      return "No connected platforms yet. User will need to connect accounts to get real analytics data."
    end
    
    summary = "Connected Platforms:\n"
    subscriptions.each do |sub|
      summary += "- #{sub.platform.titleize}: #{sub.account_name || 'Connected'}\n"
    end
    
    # Add recent performance if available
    recent_stats = get_recent_performance_summary
    if recent_stats.present?
      summary += "\nRecent Performance:\n#{recent_stats}"
    else
      summary += "\nNote: No recent video performance data available. Ask user to share specific videos or metrics for analysis."
    end
    
    summary
  end
  
  def get_current_performance_stats
    # Return actual performance stats or indicate none available
    user_videos = TikTokVideo.joins(:subscription).where(subscriptions: { user_id: current_user.id })
    recent_videos = user_videos.order(created_at: :desc).limit(5)
    
    if recent_videos.any?
      total_views = recent_videos.sum(&:view_count)
      avg_engagement = recent_videos.average { |v| v.engagement_rate }.round(2)
      "Recent performance (last 5 videos): #{total_views} total views, #{avg_engagement}% avg engagement"
    else
      "No recent performance data available - user needs to connect platforms or share specific videos"
    end
  end
  
  def get_user_performance_patterns
    # Analyze user's historical video performance patterns
    user_videos = TikTokVideo.joins(:subscription).where(subscriptions: { user_id: current_user.id })
    
    if user_videos.any?
      avg_views = user_videos.average(:view_count).round
      avg_engagement = user_videos.average { |v| v.engagement_rate }.round(2)
      total_videos = user_videos.count
      "Historical patterns (#{total_videos} videos): #{avg_views} avg views, #{avg_engagement}% avg engagement"
    else
      "No historical performance data available - user needs to share previous videos or connect platforms"
    end
  end
  
  def get_videos_for_comparison(comparison_type, video_ids = [])
    # Get videos through user's subscriptions
    user_videos = TikTokVideo.joins(:subscription).where(subscriptions: { user_id: current_user.id })
    
    case comparison_type
    when 'recent'
      user_videos.order(created_at: :desc).limit(5)
    when 'performance'
      # Get best and worst performing videos
      user_videos.order(:view_count).limit(3) + 
      user_videos.order(view_count: :desc).limit(2)
    when 'custom'
      user_videos.where(id: video_ids)
    else
      user_videos.limit(3)
    end
  end
  
  def get_comparison_analytics_context(videos)
    return "No videos available for analysis." if videos.empty?
    
    total_views = videos.sum(&:view_count)
    avg_engagement = videos.average(:engagement_rate) || 0
    
    "Total views analyzed: #{total_views}, Average engagement: #{avg_engagement.round(2)}%"
  end
  
  def get_recent_analytics_for_coaching
    # Get actual recent performance data for coaching
    user_videos = TikTokVideo.joins(:subscription).where(subscriptions: { user_id: current_user.id })
    recent_videos = user_videos.where('created_at > ?', 7.days.ago)
    
    if recent_videos.any?
      recent_performance = recent_videos.sum(&:view_count)
      recent_engagement = recent_videos.average { |v| v.engagement_rate }.round(2)
      "Recent 7 days: #{recent_videos.count} videos, #{recent_performance} total views, #{recent_engagement}% avg engagement"
    else
      "No recent analytics data available. Ask user to connect platforms or share recent video performance."
    end
  end
  
  def get_recent_performance_summary
    # Implement based on your analytics structure
    user_videos = TikTokVideo.joins(:subscription).where(subscriptions: { user_id: current_user.id })
    recent_videos = user_videos.order(created_at: :desc).limit(3)
    return nil if recent_videos.empty?
    
    total_views = recent_videos.sum(&:view_count)
    "Last 3 videos: #{total_views} total views"
  end
end 