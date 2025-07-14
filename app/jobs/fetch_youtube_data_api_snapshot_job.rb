class FetchYoutubeDataApiSnapshotJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  # Runs for all users with an active YouTube subscription
  def perform
    User.joins(:subscriptions)
        .merge(Subscription.active.where(platform: 'youtube'))
        .distinct
        .find_each(batch_size: 100) do |user|
      process_user(user)
    end
  end

  private

  def process_user(user)
    subscription = user.subscriptions.active.find_by(platform: 'youtube')
    return unless subscription && subscription.channel_id

    total_views = fetch_public_total_views(subscription.channel_id)
    return unless total_views

    today = Time.zone.today
    snapshot = YoutubeViewSnapshot.find_or_initialize_by(user: user, snapshot_date: today)
    snapshot.total_views = total_views
    snapshot.source = 'data_api'
    snapshot.save!
  rescue => e
    Rails.logger.error "[FetchYoutubeDataApiSnapshotJob] Failed for user ##{user.id}: #{e.message}"
  end

  def fetch_public_total_views(channel_id)
    api_key = get_api_key
    return nil unless api_key && channel_id

    uri = URI("https://www.googleapis.com/youtube/v3/channels")
    params = {
      part: 'statistics',
      id: channel_id,
      key: api_key
    }
    uri.query = URI.encode_www_form(params)

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true

    request = Net::HTTP::Get.new(uri)
    response = http.request(request)

    if response.code == '200'
      data = JSON.parse(response.body)
      if data['items'] && data['items'].any?
        stats = data['items'].first['statistics']
        stats['viewCount'].to_i
      else
        nil
      end
    else
      Rails.logger.error "YouTube public stats API error: #{response.body}"
      nil
    end
  end

  def get_api_key
    Rails.application.credentials.dig(:youtube, :api_key) || ENV['YOUTUBE_API_KEY']
  end
end 