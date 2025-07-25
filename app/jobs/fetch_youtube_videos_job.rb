class FetchYoutubeVideosJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  def perform(subscription_id)
    Rails.logger.info "🎬 [FetchYoutubeVideosJob] Starting video fetch for subscription #{subscription_id}"
    subscription = Subscription.find(subscription_id)
    Rails.logger.info "🎬 [FetchYoutubeVideosJob] Found subscription: #{subscription.platform} - #{subscription.account_name}"
    Rails.logger.info "🎬 [FetchYoutubeVideosJob] Channel ID: #{subscription.channel_id}"
    Rails.logger.info "🎬 [FetchYoutubeVideosJob] Auth token present: #{subscription.auth_token.present?}"
    
    youtube_service = YoutubeService.new(subscription)
    videos_data = youtube_service.get_videos(100)
    Rails.logger.info "🎬 [FetchYoutubeVideosJob] Retrieved #{videos_data.length} videos from API"
    
    videos_data.each do |vid|
      YoutubeVideo.upsert({
        subscription_id: subscription.id,
        video_id: vid[:video_id],
        title: vid[:title],
        description: vid[:description],
        view_count: vid[:view_count],
        like_count: vid[:like_count],
        comment_count: vid[:comment_count],
        published_at: vid[:published_at],
        thumbnail_url: vid[:thumbnail_url],
        created_at: Time.current,
        updated_at: Time.current
      }, unique_by: [:subscription_id, :video_id])
    end
    Rails.logger.info "Fetched #{videos_data.count} videos for subscription #{subscription.id}"
  rescue => e
    Rails.logger.error "FetchYoutubeVideosJob failed for subscription #{subscription_id}: #{e.message}"
    Rails.logger.error "FetchYoutubeVideosJob error details: #{e.backtrace.first(3).join('\n')}"
  end
end 