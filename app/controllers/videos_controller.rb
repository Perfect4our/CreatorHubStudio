class VideosController < ApplicationController
  before_action :authenticate_user!
  
  def index
    @subscriptions = current_user.subscriptions.active
    @selected_platform = params[:platform] || 'all'
    @available_platforms = @subscriptions.pluck(:platform).uniq
    @sort_by = params[:sort_by] || 'newest'
    @search_query = params[:search]
    
    # Load videos from database only - no API calls on page load
    @all_videos = []

    @subscriptions.each do |subscription|
      case subscription.platform
      when 'tiktok'
        TikTokVideo.where(subscription: subscription).each do |video|  
          @all_videos << {
            id: video.id,
            video_id: video.video_id,
            title: video.title,
            description: video.description,
            view_count: video.view_count,
            like_count: video.like_count,
            comment_count: video.comment_count,
            created_at_tiktok: video.created_at_tiktok,
            thumbnail_url: video.thumbnail_url,
            platform: 'tiktok',
            engagement_rate: video.engagement_rate,
            source: 'database'
          }
        end
      when 'youtube'
        subscription.youtube_videos.each do |video|
          @all_videos << {
            id: video.id,
            video_id: video.video_id,
            title: video.title,
            description: video.description,
            view_count: video.view_count,
            like_count: video.like_count,
            comment_count: video.comment_count,
            created_at_tiktok: video.published_at,
            thumbnail_url: video.thumbnail_url,
            platform: 'youtube',
            engagement_rate: video.engagement_rate,
            source: 'database'
          }
        end
      end
    end
    
    # Filter by platform if specified
    if @selected_platform != 'all'
      @all_videos = @all_videos.select { |v| v[:platform] == @selected_platform }
    end
    
    # Filter by search query if provided
    if @search_query.present?
      @all_videos = @all_videos.select do |video|
        video[:title]&.downcase&.include?(@search_query.downcase) ||
        video[:description]&.downcase&.include?(@search_query.downcase)
      end
    end
    
    # Sort videos
    @all_videos = sort_videos(@all_videos, @sort_by)
    
    # Implement pagination
    @page = (params[:page] || 1).to_i
    @per_page = 12
    @total_count = @all_videos.length
    @total_pages = (@total_count.to_f / @per_page).ceil
    
    start_index = (@page - 1) * @per_page
    end_index = start_index + @per_page - 1
    @videos = @all_videos[start_index..end_index] || []
  end
  
  def refresh
    # Manual refresh action - fetch new videos from APIs
    respond_to do |format|
      format.json do
        begin
          jobs_started = []
          
          current_user.subscriptions.active.each do |subscription|
            case subscription.platform
            when 'youtube'
              Rails.logger.info "[Videos::Refresh] Starting YouTube video fetch for subscription #{subscription.id}"
              FetchYoutubeVideosJob.perform_async(subscription.id)
              jobs_started << 'youtube'
            when 'tiktok'
              Rails.logger.info "[Videos::Refresh] Starting TikTok video fetch for subscription #{subscription.id}"
              FetchTikTokDataJob.perform_async(subscription.id)
              jobs_started << 'tiktok'
            end
          end
          
          if jobs_started.any?
            render json: { 
              success: true, 
              message: "Refreshing videos for #{jobs_started.join(', ')}...",
              platforms: jobs_started
            }
          else
            render json: { 
              success: false, 
              error: "No active subscriptions found to refresh" 
            }, status: 404
          end
          
        rescue => e
          Rails.logger.error "[Videos::Refresh] Error: #{e.message}"
          render json: { 
            success: false, 
            error: "Failed to start video refresh: #{e.message}" 
          }, status: 500
        end
      end
    end
  end
  
  def show
    @video = TikTokVideo.find(params[:id])
    
    # Ensure the video belongs to the current user
    unless @video.subscription.user == current_user
      redirect_to videos_path, alert: "You don't have access to this video."
      return
    end
    
    # Get daily stats for this video's platform
    @platform_stats = @video.subscription.daily_stats.recent.first(7)
  end
  
  private
  
  def calculate_engagement_rate(views, likes, comments)
    return 0 if views.nil? || views == 0
    
    total_engagement = (likes || 0) + (comments || 0)
    ((total_engagement.to_f / views) * 100).round(1)
  end
  
  def sort_videos(videos, sort_by)
    case sort_by
    when 'newest'
      videos.sort_by { |v| v[:created_at_tiktok] || Time.current }.reverse
    when 'oldest'
      videos.sort_by { |v| v[:created_at_tiktok] || Time.current }
    when 'most_viewed'
      videos.sort_by { |v| -(v[:view_count] || 0) }
    when 'least_viewed'
      videos.sort_by { |v| v[:view_count] || 0 }
    when 'engagement'
      videos.sort_by { |v| -(v[:engagement_rate] || 0) }
    else
      videos.sort_by { |v| v[:created_at_tiktok] || Time.current }.reverse
    end
  end
end
