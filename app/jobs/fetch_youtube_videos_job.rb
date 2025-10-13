class FetchYoutubeVideosJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 3

  MAX_VIDEOS = 100
  CHUNK_SIZE = 20

  def perform(subscription_id)
    start_time = Time.current
    Rails.logger.info "[YouTube::VideosJob] 🎬 Starting video fetch for subscription #{subscription_id}"
    
    # V2 PATH: Use resilient client when feature flag is enabled
    if defined?(OAUTH_V2_PIPELINE) && OAUTH_V2_PIPELINE
      return perform_v2(subscription_id, start_time)
    end
    
    # PRODUCTION FIX: Find and validate subscription with comprehensive checks
    subscription = Subscription.find_by(id: subscription_id, active: true, platform: 'youtube')
    unless subscription
      Rails.logger.info "[YouTube::VideosJob] ⏭️ Subscription #{subscription_id} not found or inactive - skipping job"
      return
    end
    
    # Validate user still exists
    unless subscription.user&.present?
      Rails.logger.error "[YouTube::VideosJob] ❌ Subscription #{subscription_id} has no valid user - skipping job"
      return
    end
    
    unless subscription.platform == 'youtube'
      Rails.logger.error "[YouTube::VideosJob] ❌ Subscription #{subscription_id} is not YouTube platform (#{subscription.platform})"
      return
    end
    
    unless subscription.active?
      Rails.logger.info "[YouTube::VideosJob] ⏸️ Subscription #{subscription_id} is inactive - skipping"
      return
    end
    
    # Broadcast job started
    DataSyncChannel.broadcast_job_started(subscription.user_id, 'fetch_youtube_videos')
    
    Rails.logger.info "[YouTube::VideosJob] 📋 Found subscription: #{subscription.account_name} (Channel: #{subscription.channel_id})"
    Rails.logger.info "[YouTube::VideosJob] 🔑 Auth token present: #{subscription.auth_token.present?}"
    
    
    youtube_service = YoutubeService.new(subscription)
    
    # Proactively refresh token if needed
    unless youtube_service.refresh_access_token_if_needed
      Rails.logger.error "[YouTube::VideosJob] ❌ Token refresh failed for subscription #{subscription_id} - marking as inactive"
      subscription.update_columns(active: false, deactivated_at: Time.current)
      return
    end

    Rails.logger.info "[YouTube::VideosJob] 🔑 Token validated - proceeding with video fetch"
    
    # Fetch videos with error handling
    begin
      videos_data = youtube_service.get_videos(MAX_VIDEOS)
      Rails.logger.info "[YouTube::VideosJob] 📥 Retrieved #{videos_data.length} videos from API"
      
      if videos_data.empty?
        Rails.logger.warn "[YouTube::VideosJob] ⚠️ No videos returned from API for subscription #{subscription_id}"
        return
      end
      
    rescue => e
      Rails.logger.error "[YouTube::VideosJob] ❌ Failed to fetch videos from API: #{e.message}"
      raise e # Re-raise to trigger Sidekiq retry
    end
    
    # Process videos in chunks for better performance and error recovery
    upsert_count = 0
    error_count = 0
    
    videos_data.each_slice(CHUNK_SIZE).with_index do |video_chunk, chunk_index|
      Rails.logger.debug "[YouTube::VideosJob] 📦 Processing chunk #{chunk_index + 1} (#{video_chunk.size} videos)"
      
      begin
        video_chunk.each do |vid|
          # Validate required fields
          next unless vid[:video_id].present?
          
          begin
            safe_upsert_video({
              subscription_id: subscription.id,
              video_id: vid[:video_id],
              title: vid[:title] || 'Untitled Video',
              description: vid[:description] || '',
              view_count: vid[:view_count] || 0,
              like_count: vid[:like_count] || 0,
              comment_count: vid[:comment_count] || 0,
              published_at: vid[:published_at] || Time.current,
              thumbnail_url: vid[:thumbnail_url] || ''
            })
            
            upsert_count += 1
          rescue => e
            error_count += 1
            Rails.logger.warn "[YouTube::VideosJob] ⚠️ Failed to upsert video #{vid[:video_id]}: #{e.message}"
          end
        end
        
      rescue => e
        Rails.logger.error "[YouTube::VideosJob] ❌ Failed to process video chunk #{chunk_index + 1}: #{e.message}"
        # Continue with next chunk instead of failing entire job
        error_count += video_chunk.size
      end
    end
    
    # Update last sync timestamp
    subscription.update_column(:last_synced_at, Time.current) if subscription.respond_to?(:last_synced_at)
    
    duration = Time.current - start_time
    Rails.logger.info "[YouTube::VideosJob] ✅ Completed video fetch for subscription #{subscription_id} in #{duration.round(2)}s"
    Rails.logger.info "[YouTube::VideosJob] 📊 Results: #{upsert_count} videos processed, #{error_count} errors"
    
    # Log warning if high error rate
    if error_count > 0 && error_count.to_f / videos_data.size > 0.1
      Rails.logger.warn "[YouTube::VideosJob] ⚠️ High error rate: #{error_count}/#{videos_data.size} videos failed to process"
    end
    
    # Broadcast completion to real-time dashboard
    if subscription
      DataSyncChannel.broadcast_video_fetch_completed(subscription.user_id, 'success', {
        videos_processed: upsert_count,
        errors: error_count,
        duration: duration.round(2),
        videos_count: YoutubeVideo.where(subscription_id: subscription_id).count
      })
      DataSyncChannel.broadcast_job_completed(subscription.user_id, 'fetch_youtube_videos', 'success', {
        videos_processed: upsert_count,
        errors: error_count
      })
      DataSyncChannel.broadcast_data_ready(subscription.user_id, 'videos', true, {
        videos_count: YoutubeVideo.where(subscription_id: subscription_id).count
      })
      Rails.logger.info "[YouTube::VideosJob] 📡 Broadcasted videos completion to user #{subscription.user_id}"
    end
    
  rescue => e
    duration = Time.current - start_time
    Rails.logger.error "[YouTube::VideosJob] ❌ Fatal error after #{duration.round(2)}s for subscription #{subscription_id}: #{e.class.name} - #{e.message}"
    Rails.logger.error "[YouTube::VideosJob] Backtrace: #{e.backtrace.first(5).join('\n')}"
    
    # Broadcast failure
    if subscription
      DataSyncChannel.broadcast_video_fetch_completed(subscription.user_id, 'failed', {
        error: e.message,
        duration: duration.round(2)
      })
      DataSyncChannel.broadcast_job_failed(subscription.user_id, 'fetch_youtube_videos', e.message)
      Rails.logger.info "[YouTube::VideosJob] 📡 Broadcasted videos failure to user #{subscription.user_id}"
    end
    
    # Handle specific error types
    case e
    when ActiveRecord::RecordNotFound
      Rails.logger.error "[YouTube::VideosJob] Subscription was deleted - not retrying"
      return
    when Net::TimeoutError, Net::ReadTimeoutError, Errno::ECONNRESET
      Rails.logger.warn "[YouTube::VideosJob] Network error - will retry with exponential backoff"
    else
      Rails.logger.warn "[YouTube::VideosJob] Unknown error - will retry with exponential backoff"
    end
    
    # Re-raise to trigger Sidekiq retry with exponential backoff
    raise e
  end

  private

  # ============== V2 RESILIENT PATH ==============
  def perform_v2(subscription_id, start_time)
    Rails.logger.info "[YouTube::VideosJob::V2] Using resilient YouTube client"
    
    # Idempotency: guard per subscription + time bucket (hour)
    time_bucket = Time.current.strftime("%Y%m%d%H")
    idempotency_key = "ytjob:videos:#{subscription_id}:#{time_bucket}"
    return if Rails.cache.read(idempotency_key).present?
    Rails.cache.write(idempotency_key, true, expires_in: 2.hours)

    subscription = Subscription.find_by(id: subscription_id, platform: 'youtube', active: true)
    return unless subscription&.user

    acct = YoutubeAccount.where(user_id: subscription.user_id, google_uid: subscription.google_account_id).first ||
           YoutubeAccount.where(user_id: subscription.user_id).order(created_at: :desc).first
    unless acct
      Rails.logger.warn "[YouTube::VideosJob::V2] No YoutubeAccount for subscription #{subscription_id}"
      return
    end

    client = Google::YoutubeClient.new(youtube_account: acct)
    
    begin
      resp = client.fetch_recent_videos(channel_id: subscription.channel_id, max_results: MAX_VIDEOS)

      case resp[:status]
      when :ok
        Rails.logger.info "[YouTube::VideosJob::V2] Videos fetched (etag_used=#{resp[:etag_used]})"
        items = resp[:data].dig("items") || []
        items.each do |item|
          video_id = item.dig("id", "videoId")
          next unless video_id
          snippet = item["snippet"] || {}
          safe_upsert_video({
            subscription_id: subscription.id,
            video_id: video_id,
            title: snippet["title"] || "Untitled",
            description: snippet["description"] || "",
            published_at: begin
              Time.parse(snippet["publishedAt"])
            rescue
              Time.current
            end,
            thumbnail_url: snippet.dig("thumbnails", "high", "url") || "",
            view_count: 0,
            like_count: 0,
            comment_count: 0
          })
        end
        Rails.logger.info "[YouTube::VideosJob::V2] Stored #{items.size} videos"
      when :not_modified
        Rails.logger.info "[YouTube::VideosJob::V2] Videos not modified, skipping write"
      end
    rescue => e
      Rails.logger.error "[YouTube::VideosJob::V2] Videos fetch failed: #{e.message}"
    end
  end

  # Safe upsert method to prevent PG::UniqueViolation errors
  def safe_upsert_video(attributes)
    begin
      # Try Rails upsert first
      YoutubeVideo.upsert(
        attributes.merge(
          created_at: Time.current,
          updated_at: Time.current
        ),
        unique_by: [:subscription_id, :video_id]
      )
    rescue NoMethodError, ActiveRecord::RecordNotUnique, PG::UniqueViolation => e
      Rails.logger.warn "[YouTube::VideosJob] Upsert failed, using find_or_initialize_by: #{e.message}"
      
      # Fallback: find existing record and update it
      video = YoutubeVideo.find_or_initialize_by(
        subscription_id: attributes[:subscription_id],
        video_id: attributes[:video_id]
      )
      
      video.assign_attributes(attributes.except(:subscription_id, :video_id))
      video.updated_at = Time.current
      video.save!
      
      Rails.logger.info "[YouTube::VideosJob] Successfully saved video via fallback method"
    end
  end
end 