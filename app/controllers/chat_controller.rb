require 'base64'

class ChatController < ApplicationController
  before_action :authenticate_user!
  protect_from_forgery with: :null_session, only: [:create]
  
  def create
    message = params[:message]&.strip
    strategy_profile_id = params[:strategy_profile_id]
    has_image = params[:has_image] == true
    
    return render json: { error: 'Message is required' }, status: :bad_request if message.blank?
    
    Rails.logger.info "[AI Chat] 📸 Image attached: #{has_image}" if has_image
    
    begin
      # Get or create user's strategy profile
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Initialize optimization service
      optimization_service = AiChatOptimizationService.new(current_user)
      
      # Build comprehensive system prompt with analytics data
      system_prompt = build_system_prompt(profile)
      user_context = build_user_context(message)
      Rails.logger.info "[AI Chat] 🚀 Building comprehensive system prompt with analytics"
      
      combined_prompt = "#{system_prompt}\n\nUser: #{user_context}"
      
      # Check for similar cached response first
      similar_response = optimization_service.find_similar_cached_response(message)
      
      if similar_response
        response = similar_response
        Rails.logger.info "[AI Chat] 🚀 Using similar cached response for user query"
      else
        # Call optimized OpenAI API
        response = optimization_service.optimized_openai_call('chat', combined_prompt, profile)
      end
      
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
      
      # Get prediction from optimized OpenAI
      optimization_service = AiChatOptimizationService.new(current_user)
      prediction = optimization_service.optimized_openai_call('prediction', prediction_prompt, profile)
      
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
      
      # Get analysis from optimized OpenAI
      optimization_service = AiChatOptimizationService.new(current_user)
      analysis = optimization_service.optimized_openai_call('comparison', comparison_prompt, profile)
      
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
      
      # Check if user has YouTube data first
      unless current_user.youtube_connected?
        render json: { 
          insights: "Connect your YouTube channel to receive personalized coaching insights based on your analytics data.",
          profile_id: profile.id,
          analytics_period: "No data available",
          data_available: false
        }
        return
      end
      
      # Get recent analytics data with error handling
      recent_analytics = get_recent_analytics_for_coaching
      
      # If no data available, provide helpful message
      if recent_analytics.is_a?(String) && recent_analytics.include?("No recent analytics")
        render json: { 
          insights: recent_analytics,
          profile_id: profile.id,
          analytics_period: "No recent data",
          data_available: false
        }
        return
      end
      
      # Build coaching analysis prompt
      coaching_prompt = build_coaching_prompt(recent_analytics, profile)
      
      # Get coaching insights from optimized OpenAI
      optimization_service = AiChatOptimizationService.new(current_user)
      coaching_insights = optimization_service.optimized_openai_call('coaching', coaching_prompt, profile)
      
      render json: { 
        insights: coaching_insights, 
        profile_id: profile.id,
        analytics_period: "Last 7 days",
        data_available: true
      }
      
    rescue => e
      Rails.logger.error "Coaching notifications error: #{e.message}"
      Rails.logger.error "Backtrace: #{e.backtrace.first(10).join('\n')}"
      
      render json: { 
        insights: "Unable to load coaching insights at this time. Please try again later or contact support if the issue persists.",
        profile_id: strategy_profile_id || 'default',
        analytics_period: "Error",
        data_available: false,
        error: true
      }
    end
  end

  def analytics
    date_range = params[:date_range] || '28'
    analysis_types = params[:analysis_types] || []
    focus = params[:focus] || 'overall'
    strategy_profile_id = params[:strategy_profile_id]
    
    begin
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Build analytics prompt
      analytics_prompt = build_analytics_prompt(date_range, analysis_types, focus, profile)
      
      # Get insights from optimized OpenAI
      optimization_service = AiChatOptimizationService.new(current_user)
      insights = optimization_service.optimized_openai_call('analytics', analytics_prompt, profile)
      
      # Save analytics insight to memory
      UserMemory.add_insight_memory(current_user, profile, "Analytics Insights", {
        date_range: date_range,
        analysis_types: analysis_types,
        focus: focus,
        insights: insights,
        timestamp: Time.current
      })
      
      render json: { insights: insights, profile_id: profile.id }
      
    rescue => e
      Rails.logger.error "Analytics error: #{e.message}"
      render json: { error: 'Failed to generate analytics insights' }, status: :internal_server_error
    end
  end

  def trending
    niche = params[:niche] || ''
    region = params[:region] || 'global'
    content_type = params[:content_type] || 'all'
    analysis_types = params[:analysis_types] || []
    strategy_profile_id = params[:strategy_profile_id]
    
    begin
      profile = get_current_strategy_profile(strategy_profile_id)
      
      # Build trending analysis prompt
      trending_prompt = build_trending_prompt(niche, region, content_type, analysis_types, profile)
      
      # Get trending insights from optimized OpenAI
      optimization_service = AiChatOptimizationService.new(current_user)
      trending_insights = optimization_service.optimized_openai_call('trending', trending_prompt, profile)
      
      # Save trending insight to memory
      UserMemory.add_insight_memory(current_user, profile, "Trending Analysis", {
        niche: niche,
        region: region,
        content_type: content_type,
        analysis_types: analysis_types,
        insights: trending_insights,
        timestamp: Time.current
      })
      
      render json: { trending_insights: trending_insights, profile_id: profile.id }
      
    rescue => e
      Rails.logger.error "Trending analysis error: #{e.message}"
      render json: { error: 'Failed to generate trending analysis' }, status: :internal_server_error
    end
  end

  def user_videos
    begin
      # Get user's connected YouTube channels and videos
      user_videos = get_user_videos_for_selection
      
      render json: {
        videos: user_videos.map do |video|
          {
            id: video.id,
            title: video.title,
            view_count: video.view_count,
            published_at: video.created_at.strftime('%b %d, %Y')
          }
        end
      }
      
    rescue => e
      Rails.logger.error "User videos error: #{e.message}"
      render json: { error: 'Failed to load videos' }, status: :internal_server_error
    end
  end

  # New action for monitoring API usage and costs
  def usage_stats
    days = params[:days]&.to_i || 7
    optimization_service = AiChatOptimizationService.new(current_user)
    stats = optimization_service.get_usage_stats(days)
    
    render json: {
      usage_stats: stats,
      cost_optimization: {
        enabled: true,
        cache_hit_rate: calculate_cache_hit_rate(stats),
        token_savings: calculate_token_savings(stats)
      }
    }
    
  rescue => e
    Rails.logger.error "Usage stats error: #{e.message}"
    render json: { error: 'Failed to retrieve usage statistics' }, status: :internal_server_error
  end
  
  def refresh_analytics
    begin
      # Check if user has YouTube connection
      unless current_user.youtube_connected?
        render json: { 
          success: false, 
          message: 'Please connect your YouTube channel first to refresh analytics data.' 
        }
        return
      end
      
      # Get user's YouTube subscriptions and trigger comprehensive analytics refresh
      youtube_subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
      
      if youtube_subscriptions.empty?
        render json: { 
          success: false, 
          message: 'No active YouTube channels found.' 
        }
        return
      end
      
      # Enqueue comprehensive analytics job for each subscription
      jobs_enqueued = 0
      youtube_subscriptions.each do |subscription|
        FetchYoutubeAnalyticsJob.perform_async(subscription.id)
        jobs_enqueued += 1
        Rails.logger.info "[ChatController] Enqueued comprehensive analytics job for subscription #{subscription.id}"
      end
      
      render json: { 
        success: true, 
        message: "Analytics refresh started for #{jobs_enqueued} channel#{'s' if jobs_enqueued != 1}. Data will be updated shortly.",
        jobs_enqueued: jobs_enqueued
      }
      
    rescue => e
      Rails.logger.error "Analytics refresh error: #{e.message}"
      render json: { 
        success: false, 
        message: 'Failed to start analytics refresh. Please try again later.' 
      }
    end
  end
  
  def analyze_image
    begin
      image_file = params[:image]
      
      unless image_file.present?
        render json: { success: false, error: 'No image provided' }
        return
      end

      # Validate file type
      unless image_file.content_type.start_with?('image/')
        render json: { success: false, error: 'Invalid file type. Please upload an image.' }
        return
      end

      # Validate file size (10MB max)
      if image_file.size > 10.megabytes
        render json: { success: false, error: 'Image too large. Maximum size is 10MB.' }
        return
      end

      # Convert image to base64 for OpenAI Vision API
      base64_image = Base64.strict_encode64(image_file.read)
      
      # Get cost-efficient image analysis
      analysis = analyze_image_with_openai(base64_image, image_file.content_type)
      
      render json: { 
        success: true, 
        analysis: analysis,
        filename: image_file.original_filename
      }
      
    rescue => e
      Rails.logger.error "Image analysis error: #{e.message}"
      render json: { 
        success: false, 
        error: 'Failed to analyze image. Please try again.' 
      }
    end
  end
  
  private
  
  def build_simple_system_prompt(profile)
    <<~PROMPT
      You are an AI Strategist for content creators - friendly, honest, and data-driven.
      
      PROFILE CONTEXT:
      - Profile: #{profile.name}
      - Description: #{profile.description}
      - Memory Summary: #{profile.memory_summary}
      
      You excel at analyzing images and screenshots, providing detailed insights about:
      - Visual design and composition
      - Data visualization and analytics interpretation
      - User interface feedback
      - Content optimization suggestions
      - Performance insights from screenshots
      
      Always provide specific, actionable advice based on what you see in images.
      Be direct and helpful without needing to analyze historical data.
    PROMPT
  end
  
  def analyze_image_with_openai(base64_image, content_type)
    # Use cost-optimized prompt for image analysis
    prompt = <<~PROMPT
      Analyze this image and provide a concise, detailed description focusing on:
      
      1. Main subjects/objects (what's in the image)
      2. Setting/environment (where it's taken)
      3. Key visual elements (colors, composition, style)
      4. Any text or data visible
      5. Context clues for content creation (if relevant)
      
      Keep response under 150 words but be specific and detailed.
    PROMPT

    response = openai_client.chat.completions.create({
      model: "gpt-4o-mini", # Cost-efficient model with vision
      messages: [
        {
          role: "user",
          content: [
            {
              type: "text",
              text: prompt
            },
            {
              type: "image_url",
              image_url: {
                url: "data:#{content_type};base64,#{base64_image}",
                detail: "low" # Lower cost, sufficient for most use cases
              }
            }
          ]
        }
      ],
      max_tokens: 200, # Limit response length for cost control
      temperature: 0.3 # Lower temperature for more consistent analysis
    })

    # Extract and clean the response
    analysis_text = response.dig("choices", 0, "message", "content")
    return analysis_text&.strip || "Unable to analyze image."
  
  rescue => e
    Rails.logger.error "OpenAI Vision API error: #{e.message}"
    return "Image analysis temporarily unavailable. You can still describe the image in your message."
  end

  def openai_client
    @openai_client ||= OpenAI::Client.new(access_token: Rails.application.credentials.dig(:openai, :api_key))
  end
  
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
    # Get comprehensive insights for coaching
    insights_service = AiYoutubeInsightsService.new(current_user, 28)
    comprehensive_insights = insights_service.get_comprehensive_insights
    
    if comprehensive_insights[:status] == 'no_data'
      return build_no_data_coaching_prompt(profile)
    end
    
    # Extract key insights for AI analysis
    channel_performance = comprehensive_insights[:channel_performance]
    content_analysis = comprehensive_insights[:content_analysis]
    optimization_opportunities = comprehensive_insights[:optimization_opportunities]
    actionable_recommendations = comprehensive_insights[:actionable_recommendations]
    
    <<~PROMPT
      You are an expert YouTube growth coach with access to comprehensive channel analytics. Provide strategic coaching insights based on real performance data.
      
      CHANNEL PERFORMANCE ANALYSIS:
      #{format_channel_performance_for_ai(channel_performance)}
      
      CONTENT STRATEGY INSIGHTS:
      #{format_content_analysis_for_ai(content_analysis)}
      
      OPTIMIZATION OPPORTUNITIES:
      #{format_optimization_opportunities_for_ai(optimization_opportunities)}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Based on this comprehensive data analysis, provide strategic coaching insights in the following format:
      
      ## 📈 Performance Analysis
      Analyze the current performance trends and what they indicate about channel health.
      
      ## 🎯 Priority Areas for Improvement  
      Identify the top 3 areas that would have the biggest impact on growth.
      
      ## 🚀 Growth Opportunities
      Highlight specific opportunities for accelerating growth based on the data.
      
      ## ⚠️ Concerns to Address
      Point out any declining metrics or concerning patterns that need attention.
      
      ## 💡 Actionable Next Steps
      Provide 5 specific, data-driven actions the creator should take in the next 7 days.
      
      ## 🔮 Growth Predictions
      Based on current trends, predict likely outcomes and milestone achievements.
      
      Focus on insights that are:
      - Backed by the actual data provided
      - Specific and actionable 
      - Realistic and achievable
      - Encouraging but honest
      
      Use emojis and clear formatting. Be the strategic partner this creator needs to reach their next level.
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
    # Get comprehensive analytics using the new AI insights service
    insights_service = AiYoutubeInsightsService.new(current_user, 28)
    comprehensive_data = insights_service.get_comprehensive_insights
    
    if comprehensive_data[:status] == 'no_data'
      return comprehensive_data[:message]
    end
    
    # Build detailed summary from comprehensive insights
    channel_performance = comprehensive_data[:channel_performance]
    content_analysis = comprehensive_data[:content_analysis]
    metadata = comprehensive_data[:metadata]
    
    summary = "📊 **Channel Analytics Summary (Last #{metadata[:date_range]} days)**\n\n"
    
    # Performance Overview
    if channel_performance[:overview]
      overview = channel_performance[:overview]
      summary += "**Performance Metrics:**\n"
      summary += "• Total Views: #{overview[:total_views]&.to_s&.reverse&.gsub(/(\d{3})(?=\d)/, '\\1,')&.reverse || 'N/A'}\n"
      summary += "• Subscribers Gained: #{overview[:total_subscribers_gained] || 0}\n"
      summary += "• Daily Average Views: #{overview[:average_daily_views]&.round || 0}\n"
      summary += "• View Growth Rate: #{overview[:view_growth_rate]}%\n"
      summary += "• Subscriber Growth Rate: #{overview[:subscriber_growth_rate]}%\n\n"
    end
    
    # Trend Analysis
    if channel_performance[:performance_trends]
      trends = channel_performance[:performance_trends]
      summary += "**Performance Trends:**\n"
      summary += "• Views Trend: #{trends[:views_trend]&.titleize || 'Unknown'}\n"
      summary += "• Subscriber Trend: #{trends[:subscriber_trend]&.titleize || 'Unknown'}\n"
      summary += "• Consistency Score: #{trends[:consistency_score]}/100\n\n"
    end
    
    # Content Insights
    if content_analysis[:video_performance]
      content = content_analysis[:video_performance]
      summary += "**Content Performance:**\n"
      summary += "• Videos Published: #{content[:total_videos] || 0}\n"
      summary += "• Average Views per Video: #{content[:average_views_per_video]&.round || 0}\n"
      
      if content[:top_performing_videos]&.any?
        top_video = content[:top_performing_videos].first
        summary += "• Top Video: \"#{top_video[:title]&.truncate(50)}\" (#{top_video[:views]} views)\n"
      end
      summary += "\n"
    end
    
    # Data Quality
    summary += "**Data Quality:** #{metadata[:data_quality]&.titleize} (#{metadata[:channels_analyzed]} channel#{'s' if metadata[:channels_analyzed] != 1} analyzed)\n"
    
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
    # Use comprehensive insights service for coaching analytics
    insights_service = AiYoutubeInsightsService.new(current_user, 7) # Last 7 days for recent analysis
    comprehensive_data = insights_service.get_comprehensive_insights
    
    if comprehensive_data[:status] == 'no_data'
      return "No recent analytics data available. Connect your YouTube channel to get personalized coaching insights."
    end
    
    # Format recent performance summary
    channel_performance = comprehensive_data[:channel_performance]
    content_analysis = comprehensive_data[:content_analysis]
    
    summary = "📊 Recent Performance (Last 7 days):\n"
    
    if channel_performance[:overview]
      overview = channel_performance[:overview]
      summary += "• Views: #{overview[:total_views] || 0}\n"
      summary += "• Subscribers Gained: #{overview[:total_subscribers_gained] || 0}\n"
      summary += "• Videos Published: #{content_analysis.dig(:video_performance, :total_videos) || 0}\n"
      summary += "• Growth Trend: #{channel_performance.dig(:performance_trends, :views_trend)&.titleize || 'Stable'}\n"
    end
    
    if content_analysis[:video_performance][:top_performing_videos]&.any?
      top_video = content_analysis[:video_performance][:top_performing_videos].first
      summary += "• Top Video: \"#{top_video[:title]&.truncate(40)}\" (#{top_video[:views]} views)\n"
    end
    
    summary
  end
  
  def get_recent_performance_summary
    # Implement based on your analytics structure
    user_videos = TikTokVideo.joins(:subscription).where(subscriptions: { user_id: current_user.id })
    recent_videos = user_videos.order(created_at: :desc).limit(3)
    return nil if recent_videos.empty?
    
    total_views = recent_videos.sum(&:view_count)
    "Last 3 videos: #{total_views} total views"
  end

  def build_analytics_prompt(date_range, analysis_types, focus, profile)
    # Use comprehensive insights service for analytics
    insights_service = AiYoutubeInsightsService.new(current_user, date_range.to_i)
    comprehensive_insights = insights_service.get_comprehensive_insights
    
    if comprehensive_insights[:status] == 'no_data'
      return build_no_data_analytics_prompt(date_range, analysis_types, focus, profile)
    end
    
    # Extract relevant insights based on analysis types
    relevant_insights = extract_relevant_insights(comprehensive_insights, analysis_types, focus)
    
    <<~PROMPT
      You are an advanced YouTube analytics expert with access to comprehensive channel data. Provide strategic analytics insights based on the requested analysis.
      
      ANALYTICS REQUEST:
      - Date Range: Last #{date_range} days
      - Analysis Types: #{analysis_types.join(', ')}
      - Focus Area: #{focus}
      - Data Quality: #{comprehensive_insights.dig(:metadata, :data_quality)&.titleize}
      
      COMPREHENSIVE ANALYTICS DATA:
      #{format_comprehensive_insights_for_ai(relevant_insights)}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Based on the requested analysis types (#{analysis_types.join(', ')}), provide insights in these sections:
      
      ## 📈 Performance Trends Analysis
      Analyze key performance indicators and their trends over the specified period.
      
      ## 📊 Data-Driven Insights  
      Extract meaningful patterns and correlations from the analytics data.
      
      ## 🎯 Strategic Optimization Opportunities
      Identify specific areas where optimization could drive significant improvement.
      
      ## 🔍 Deep Dive Analysis
      Provide detailed analysis based on the focus area: #{focus}
      
      ## 📅 Actionable Recommendations
      Give specific, data-backed recommendations the creator can implement immediately.
      
      ## 🔮 Performance Predictions & Forecasting
      Based on current trends, predict future performance and milestone achievements.
      
      ## 📋 Key Metrics Summary
      Summarize the most important metrics and what they mean for channel growth.
      
      Focus on insights that are:
      - Directly supported by the analytics data provided
      - Specific to the requested analysis types
      - Actionable and implementable
      - Strategic for long-term growth
      
      Use data visualizations concepts, specific numbers, and clear formatting with emojis.
    PROMPT
  end

  def build_trending_prompt(niche, region, content_type, analysis_types, profile)
    user_context = get_user_content_context
    
    <<~PROMPT
      You are a trending topics and content strategy expert. Analyze current trends and opportunities.
      
      TRENDING ANALYSIS REQUEST:
      - Content Niche: #{niche.present? ? niche : 'Auto-detect from user content'}
      - Geographic Focus: #{region}
      - Content Type: #{content_type}
      - Analysis Depth: #{analysis_types.join(', ')}
      
      USER CONTENT CONTEXT:
      #{user_context}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Please provide comprehensive trending analysis including:
      1. 🔥 Current Trending Topics
      2. 📈 Emerging Opportunities
      3. ⏰ Optimal Timing Strategies
      4. 🎯 Content Format Recommendations
      5. 🏆 Competitive Positioning
      6. 💡 Actionable Content Ideas
      
      Focus on trends that align with the user's existing content style and audience.
    PROMPT
  end

  def get_analytics_data_for_range(days)
    # Get user's YouTube data for the specified range
    cutoff_date = days.days.ago
    
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    return "No YouTube channels connected" if subscriptions.empty?
    
    # Get videos from the date range
    user_videos = TikTokVideo.joins(:subscription)
                            .where(subscriptions: { user_id: current_user.id })
                            .where('created_at > ?', cutoff_date)
    
    if user_videos.any?
      total_views = user_videos.sum(&:view_count)
      total_videos = user_videos.count
      avg_views = (total_views.to_f / total_videos).round
      
      "Analytics Summary (Last #{days} days):\n" \
      "- Total Videos: #{total_videos}\n" \
      "- Total Views: #{total_views}\n" \
      "- Average Views per Video: #{avg_views}\n" \
      "- Channels: #{subscriptions.pluck(:account_name).join(', ')}"
    else
      "No video data available for the selected date range. User may need to upload more content or connect YouTube channels."
    end
  end

  def get_user_content_context
    # Analyze user's content to understand their niche and style
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    return "No content analysis available - user needs to connect YouTube channels" if subscriptions.empty?
    
    recent_videos = TikTokVideo.joins(:subscription)
                              .where(subscriptions: { user_id: current_user.id })
                              .order(created_at: :desc)
                              .limit(10)
    
    if recent_videos.any?
      total_views = recent_videos.sum(&:view_count)
      top_performing = recent_videos.order(:view_count).last
      
      "User Content Analysis:\n" \
      "- Recent Videos: #{recent_videos.count}\n" \
      "- Total Recent Views: #{total_views}\n" \
      "- Top Performing Video: #{top_performing&.title || 'N/A'}\n" \
      "- Content Style: #{analyze_content_style(recent_videos)}\n" \
      "- Channels: #{subscriptions.pluck(:account_name).join(', ')}"
    else
      "Limited content data available. Analyze based on connected channels: #{subscriptions.pluck(:account_name).join(', ')}"
    end
  end

  def analyze_content_style(videos)
    # Simple content style analysis based on video titles and performance
    return "Varied content" if videos.empty?
    
    # You could implement more sophisticated analysis here
    # For now, return a basic assessment
    "Mixed content style based on #{videos.count} recent uploads"
  end

  def get_user_videos_for_selection
    # Get user's videos for the comparison modal
    TikTokVideo.joins(:subscription)
               .where(subscriptions: { user_id: current_user.id })
               .order(created_at: :desc)
               .limit(20)
  end

  # AI Coaching Data Formatting Methods
  def build_no_data_coaching_prompt(profile)
    <<~PROMPT
      You are a YouTube growth coach helping a creator who hasn't connected their channel data yet.
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Since no analytics data is available, provide general coaching guidance:
      
      ## 🚀 Getting Started with YouTube Growth
      Provide foundational advice for channel growth and optimization.
      
      ## 📊 The Importance of Analytics  
      Explain why connecting YouTube analytics is crucial for growth coaching.
      
      ## 🎯 Basic Best Practices
      Share essential YouTube best practices that apply to all creators.
      
      ## 💡 Next Steps
      Guide them through connecting their YouTube channel and setting up analytics tracking.
      
      Be encouraging and focus on the potential for growth once they have data to analyze.
    PROMPT
  end

  def format_channel_performance_for_ai(channel_performance)
    return "No channel performance data available." unless channel_performance
    
    overview = channel_performance[:overview] || {}
    trends = channel_performance[:performance_trends] || {}
    comparative = channel_performance[:comparative_metrics] || {}
    
    formatted = "📊 PERFORMANCE OVERVIEW:\n"
    formatted += "- Total Views: #{overview[:total_views] || 0}\n"
    formatted += "- Subscribers Gained: #{overview[:total_subscribers_gained] || 0}\n"
    formatted += "- Daily Average Views: #{overview[:average_daily_views]&.round || 0}\n"
    formatted += "- View Growth Rate: #{overview[:view_growth_rate]}%\n"
    formatted += "- Subscriber Growth Rate: #{overview[:subscriber_growth_rate]}%\n\n"
    
    formatted += "📈 TREND ANALYSIS:\n"
    formatted += "- Views Trend: #{trends[:views_trend]&.titleize || 'Unknown'}\n"
    formatted += "- Subscriber Trend: #{trends[:subscriber_trend]&.titleize || 'Unknown'}\n"
    formatted += "- Consistency Score: #{trends[:consistency_score]}/100\n"
    
    if trends[:peak_performance_days]&.any?
      formatted += "- Peak Days: #{trends[:peak_performance_days].first(3).map { |d| "#{d[:date]} (#{d[:views]} views)" }.join(', ')}\n"
    end
    
    if comparative[:vs_previous_period]
      comp = comparative[:vs_previous_period]
      formatted += "\n🔄 VS PREVIOUS PERIOD:\n"
      formatted += "- Views Change: #{comp[:views_change]}%\n"
      formatted += "- Subscribers Change: #{comp[:subscribers_change]}%\n"
      formatted += "- Direction: #{comp[:performance_direction]&.humanize}\n"
    end
    
    formatted
  end

  def format_content_analysis_for_ai(content_analysis)
    return "No content analysis data available." unless content_analysis
    
    video_performance = content_analysis[:video_performance] || {}
    content_patterns = content_analysis[:content_patterns] || {}
    
    formatted = "🎬 VIDEO PERFORMANCE:\n"
    formatted += "- Total Videos: #{video_performance[:total_videos] || 0}\n"
    formatted += "- Average Views per Video: #{video_performance[:average_views_per_video]&.round || 0}\n"
    
    if video_performance[:top_performing_videos]&.any?
      formatted += "\n🏆 TOP PERFORMING VIDEOS:\n"
      video_performance[:top_performing_videos].first(3).each_with_index do |video, index|
        formatted += "#{index + 1}. \"#{video[:title]&.truncate(50)}\" - #{video[:views]} views\n"
      end
    end
    
    if video_performance[:underperforming_videos]&.any?
      formatted += "\n⚠️ UNDERPERFORMING VIDEOS: #{video_performance[:underperforming_videos].count} identified\n"
    end
    
    if content_patterns[:optimal_upload_times]
      formatted += "\n⏰ UPLOAD TIMING INSIGHTS:\n"
      formatted += "- Recommendation: #{content_patterns[:optimal_upload_times][:recommendation] || 'Analyze patterns'}\n"
    end
    
    formatted
  end

  def format_optimization_opportunities_for_ai(optimization_opportunities)
    return "No optimization opportunities data available." unless optimization_opportunities
    
    content_opt = optimization_opportunities[:content_optimization] || {}
    timing_opt = optimization_opportunities[:timing_optimization] || {}
    engagement_opt = optimization_opportunities[:engagement_optimization] || {}
    
    formatted = "⚡ CONTENT OPTIMIZATION:\n"
    formatted += "- Thumbnails: #{content_opt[:thumbnail_opportunities][:recommendation] || 'Optimize for better CTR'}\n"
    formatted += "- Titles: #{content_opt[:title_optimization][:recommendation] || 'Test different title formats'}\n"
    formatted += "- Descriptions: #{content_opt[:description_optimization][:recommendation] || 'Improve for discovery'}\n"
    formatted += "- Tags: #{content_opt[:tag_optimization][:recommendation] || 'Use more relevant tags'}\n\n"
    
    formatted += "⏰ TIMING OPTIMIZATION:\n"
    formatted += "- Upload Schedule: #{timing_opt[:upload_schedule_recommendations][:recommendation] || 'Find optimal times'}\n"
    formatted += "- Posting Frequency: #{timing_opt[:posting_frequency_advice][:recommendation] || 'Maintain consistency'}\n\n"
    
    formatted += "🤝 ENGAGEMENT OPTIMIZATION:\n"
    formatted += "- Call-to-Actions: #{engagement_opt[:call_to_action_improvements][:recommendation] || 'Improve CTAs'}\n"
    formatted += "- Community Engagement: #{engagement_opt[:community_engagement_opportunities][:recommendation] || 'Engage more with audience'}\n"
    
    formatted
  end

  # Enhanced Analytics Helper Methods
  def build_no_data_analytics_prompt(date_range, analysis_types, focus, profile)
    <<~PROMPT
      You are a YouTube analytics expert helping a creator who needs to connect their channel data.
      
      ANALYTICS REQUEST:
      - Date Range: Last #{date_range} days
      - Analysis Types: #{analysis_types.join(', ')}
      - Focus Area: #{focus}
      
      PROFILE CONTEXT: #{profile.name} - #{profile.description}
      
      Since no analytics data is available, provide guidance on:
      
      ## 📊 Setting Up Analytics Tracking
      Explain how to connect YouTube Analytics for the requested analysis types.
      
      ## 🎯 What Analytics Can Reveal
      Describe what insights would be available once analytics are connected for #{focus} analysis.
      
      ## 📈 Expected Benefits
      Explain how the requested analysis types (#{analysis_types.join(', ')}) would help improve their channel.
      
      ## 💡 Next Steps
      Guide them through connecting YouTube Analytics and setting up proper tracking.
      
      Be encouraging about the potential insights they'll gain once connected.
    PROMPT
  end

  def extract_relevant_insights(comprehensive_insights, analysis_types, focus)
    relevant_data = {}
    
    # Always include core performance data
    relevant_data[:channel_performance] = comprehensive_insights[:channel_performance]
    relevant_data[:metadata] = comprehensive_insights[:metadata]
    
    # Include data based on analysis types
    analysis_types.each do |type|
      case type
      when 'growth'
        relevant_data[:growth_patterns] = comprehensive_insights[:growth_patterns]
        relevant_data[:trend_analysis] = comprehensive_insights[:trend_analysis]
      when 'audience'
        relevant_data[:audience_insights] = comprehensive_insights[:audience_insights]
      when 'content'
        relevant_data[:content_analysis] = comprehensive_insights[:content_analysis]
      when 'monetization'
        # Would include monetization data if available
        relevant_data[:monetization_note] = "Monetization insights require YouTube Partner Program data"
      when 'competition'
        relevant_data[:competitive_position] = comprehensive_insights[:competitive_position]
      end
    end
    
    # Include data based on focus area
    case focus
    when 'recent'
      relevant_data[:recent_focus] = "Focus on last #{comprehensive_insights.dig(:metadata, :date_range)} days of data"
    when 'trending'
      relevant_data[:trend_analysis] = comprehensive_insights[:trend_analysis]
    when 'optimization'
      relevant_data[:optimization_opportunities] = comprehensive_insights[:optimization_opportunities]
    when 'predictions'
      relevant_data[:growth_patterns] = comprehensive_insights[:growth_patterns]
    end
    
    relevant_data
  end

  def format_comprehensive_insights_for_ai(insights)
    formatted = ""
    
    # Channel Performance
    if insights[:channel_performance]
      formatted += format_channel_performance_for_ai(insights[:channel_performance])
      formatted += "\n"
    end
    
    # Content Analysis
    if insights[:content_analysis]
      formatted += format_content_analysis_for_ai(insights[:content_analysis])
      formatted += "\n"
    end
    
    # Growth Patterns
    if insights[:growth_patterns]
      formatted += format_growth_patterns_for_ai(insights[:growth_patterns])
      formatted += "\n"
    end
    
    # Audience Insights
    if insights[:audience_insights]
      formatted += format_audience_insights_for_ai(insights[:audience_insights])
      formatted += "\n"
    end
    
    # Optimization Opportunities
    if insights[:optimization_opportunities]
      formatted += format_optimization_opportunities_for_ai(insights[:optimization_opportunities])
      formatted += "\n"
    end
    
    # Competitive Position
    if insights[:competitive_position]
      formatted += format_competitive_position_for_ai(insights[:competitive_position])
      formatted += "\n"
    end
    
    # Trend Analysis
    if insights[:trend_analysis]
      formatted += format_trend_analysis_for_ai(insights[:trend_analysis])
      formatted += "\n"
    end
    
    # Metadata
    if insights[:metadata]
      formatted += "📋 DATA SUMMARY:\n"
      formatted += "- Date Range: #{insights[:metadata][:date_range]} days\n"
      formatted += "- Channels Analyzed: #{insights[:metadata][:channels_analyzed]}\n"
      formatted += "- Data Quality: #{insights[:metadata][:data_quality]&.titleize}\n"
      formatted += "- Generated: #{insights[:metadata][:generated_at]&.strftime('%Y-%m-%d %H:%M')}\n"
    end
    
    formatted
  end

  def format_growth_patterns_for_ai(growth_patterns)
    return "No growth pattern data available." unless growth_patterns
    
    formatted = "📈 GROWTH PATTERNS:\n"
    
    if growth_patterns[:growth_trajectory]
      trajectory = growth_patterns[:growth_trajectory]
      formatted += "- Overall Trend: #{trajectory[:overall_trend]&.titleize || 'Unknown'}\n"
      formatted += "- Growth Acceleration: #{trajectory[:growth_acceleration] || 'N/A'}\n"
      
      if trajectory[:projected_growth]
        formatted += "- Projected Growth: #{trajectory[:projected_growth][:note] || 'Analysis based on current trends'}\n"
      end
    end
    
    if growth_patterns[:growth_challenges]
      challenges = growth_patterns[:growth_challenges]
      formatted += "\n⚠️ GROWTH CHALLENGES:\n"
      challenges.each do |key, value|
        formatted += "- #{key.to_s.humanize}: #{value.is_a?(Array) ? "#{value.count} identified" : value}\n"
      end
    end
    
    formatted
  end

  def format_audience_insights_for_ai(audience_insights)
    return "No audience insights data available." unless audience_insights
    
    formatted = "👥 AUDIENCE INSIGHTS:\n"
    
    if audience_insights[:demographics]
      formatted += "- Demographics: #{audience_insights[:demographics][:note] || 'Connect YouTube Analytics for demographic data'}\n"
    end
    
    if audience_insights[:behavior_patterns]
      patterns = audience_insights[:behavior_patterns]
      formatted += "- Peak Viewing: #{patterns[:peak_viewing_hours][:recommendation] || 'Analyze viewing patterns'}\n"
      formatted += "- Engagement: #{patterns[:engagement_patterns][:recommendation] || 'Study engagement behavior'}\n"
      formatted += "- Retention: #{patterns[:retention_insights][:recommendation] || 'Focus on audience retention'}\n"
    end
    
    if audience_insights[:audience_growth]
      growth = audience_insights[:audience_growth]
      formatted += "\n📊 AUDIENCE GROWTH:\n"
      formatted += "- Subscriber Sources: #{growth[:subscriber_sources][:recommendation] || 'Optimize acquisition channels'}\n"
      formatted += "- Retention Rate: #{growth[:retention_rate] || 'N/A'}\n"
    end
    
    formatted
  end

  def format_competitive_position_for_ai(competitive_position)
    return "No competitive position data available." unless competitive_position
    
    formatted = "🏆 COMPETITIVE POSITION:\n"
    
    if competitive_position[:niche_analysis]
      niche = competitive_position[:niche_analysis]
      formatted += "- Content Category: #{niche[:content_category]&.titleize || 'General'}\n"
      formatted += "- Competition Level: #{niche[:niche_competition_level]&.titleize || 'Moderate'}\n"
      formatted += "- Market Position: #{niche[:market_positioning][:status] || 'Emerging'}\n"
    end
    
    if competitive_position[:benchmarking]
      benchmarking = competitive_position[:benchmarking]
      formatted += "\n📊 BENCHMARKING:\n"
      benchmarking.each do |key, value|
        formatted += "- #{key.to_s.humanize}: #{value[:note] || value}\n"
      end
    end
    
    formatted
  end

  def format_trend_analysis_for_ai(trend_analysis)
    return "No trend analysis data available." unless trend_analysis
    
    formatted = "📈 TREND ANALYSIS:\n"
    
    if trend_analysis[:content_trends]
      content_trends = trend_analysis[:content_trends]
      formatted += "- Trending Topics: #{content_trends[:trending_topics_in_niche]&.any? ? content_trends[:trending_topics_in_niche].count : 0} identified\n"
      formatted += "- Seasonal Trends: #{content_trends[:seasonal_content_trends][:recommendation] || 'Plan for seasonal content'}\n"
      formatted += "- Format Trends: #{content_trends[:emerging_format_trends]&.any? ? content_trends[:emerging_format_trends].count : 0} emerging formats\n"
    end
    
    if trend_analysis[:platform_trends]
      platform_trends = trend_analysis[:platform_trends]
      formatted += "\n🔄 PLATFORM TRENDS:\n"
      formatted += "- Algorithm Impact: #{platform_trends[:algorithm_changes_impact][:recommendation] || 'Stay updated with changes'}\n"
      formatted += "- Feature Opportunities: #{platform_trends[:feature_adoption_opportunities]&.join(', ') || 'Explore new features'}\n"
    end
    
    formatted
  end

  # Helper methods for usage statistics
  def calculate_cache_hit_rate(stats)
    # This would need to be tracked separately in a production system
    # For now, return an estimated rate based on optimization service usage
    return 0.0 if stats[:total_tokens] == 0
    
    # Estimate cache effectiveness (simplified calculation)
    estimated_cache_hits = stats[:usage_by_type].values.sum { |type_stats| type_stats[:count] } * 0.3
    total_requests = stats[:usage_by_type].values.sum { |type_stats| type_stats[:count] }
    
    return 0.0 if total_requests == 0
    (estimated_cache_hits / total_requests * 100).round(1)
  end

  def calculate_token_savings(stats)
    # Estimate token savings from optimization strategies
    # In production, this would compare against baseline usage
    base_tokens_per_request = 2000 # Estimated baseline
    current_avg_tokens = stats[:total_tokens] / [stats[:usage_by_type].values.sum { |type_stats| type_stats[:count] }, 1].max
    
    savings_percentage = ((base_tokens_per_request - current_avg_tokens) / base_tokens_per_request * 100).round(1)
    [savings_percentage, 0].max # Don't show negative savings
  end
end
