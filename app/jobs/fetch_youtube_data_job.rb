# app/jobs/fetch_youtube_data_job.rb
class FetchYoutubeDataJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  MAX_DAYS = 28

  def perform(subscription_id)
    sub = Subscription.find_by(id: subscription_id)
    return Rails.logger.error("[FetchYT] subscription #{subscription_id} not found") unless sub
    return Rails.logger.error("[FetchYT] #{subscription_id} not youtube")            unless sub.youtube?
    return Rails.logger.info ("[FetchYT] #{subscription_id} inactive – skip")        unless sub.active?

    yt = YoutubeService.new(sub)

    # ------------------------------------------------------------------
    # 1. Decide which dates we still need to fetch
    # ------------------------------------------------------------------
    existing_dates = YoutubeAnalyticsData
                       .where(subscription_id: sub.id)
                       .pluck(:date)               # => [#<Date ...>, …]

    wanted_dates   = (0...(MAX_DAYS)).map { |d| d.days.ago.to_date }.reverse
    missing_dates  = wanted_dates - existing_dates

    Rails.logger.info "[FetchYT] sub #{sub.id} missing #{missing_dates.size} days"

    # ------------------------------------------------------------------
    # 2. Fetch each missing day & upsert
    # ------------------------------------------------------------------
    upserts = []

    missing_dates.each do |day|
      iso = day.iso8601
      data = yt.fetch_daily_analytics(iso)  # { views:, subs:, revenue: } or nil
      next unless data

      upserts << {
        subscription_id:  sub.id,
        channel_id:       yt.channel_id,
        date:             day,
        views:            data[:views],
        subscribers_gained:  data[:subs],
        net_subscribers:     data[:subs],   # refine later if you track lost
        estimated_revenue:   data[:revenue],
        fetched_at:       Time.current,
        created_at:       Time.current,
        updated_at:       Time.current
      }
    rescue => e
      Rails.logger.error "[FetchYT] #{sub.id} #{iso} failed – #{e.message}"
    end

    if upserts.any?
      YoutubeAnalyticsData.insert_all(upserts, unique_by: %i[subscription_id date])
      Rails.logger.info "[FetchYT] sub #{sub.id} inserted #{upserts.size} rows"
    else
      Rails.logger.info "[FetchYT] sub #{sub.id} – nothing new to insert"
    end

    # ------------------------------------------------------------------
    # 3. Re‑enqueue for the next run
    # ------------------------------------------------------------------
    self.class.perform_in(1.hour, sub.id)
  rescue => e
    Rails.logger.error "[FetchYT] fatal #{e.class}: #{e.message}"
    self.class.perform_in(30.minutes, subscription_id)  # retry later
  end
end