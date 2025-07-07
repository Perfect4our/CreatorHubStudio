module Api
  module V1
    class VideosController < ApplicationController
      before_action :authenticate_user!
      
      def index
        days = params[:days]&.to_i || 28
        start_date = days.days.ago.to_date

        videos = Video.none # placeholder
        platform = params[:platform]
        if platform == 'youtube'
          # YouTube videos via subscriptions
          subs = current_user.subscriptions.active.by_platform('youtube')
          vids = []
          subs.each do |sub|
            # Attempt to use cached db records first (YoutubeAnalyticsData may store videos in future)
            service = YoutubeService.new(sub)
            begin
              vids += service.get_videos(50) # returns hashes
            rescue => e
              Rails.logger.warn "VideosController YouTube fetch error: #{e.message}"
            end
          end
          videos = vids.select { |v| v[:published_at].to_date >= start_date }
        end

        render json: {
          success: true,
          videos: videos.map { |v| { title: v[:title], thumbnail: v[:thumbnail_url], date: v[:published_at].to_date } }
        }
      end
      
      def show
        video = TikTokVideo.find_by(id: params[:id])
        
        if video && video.subscription.user_id == current_user.id
          render json: {
            success: true,
            video: video.as_json(
              except: [:created_at, :updated_at],
              methods: [:engagement_rate, :thumbnail_url]
            )
          }
        else
          render json: { error: 'Video not found' }, status: :not_found
        end
      end
    end
  end
end
