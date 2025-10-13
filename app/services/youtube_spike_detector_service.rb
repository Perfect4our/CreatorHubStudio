class YoutubeSpikeDetectorService
  WINDOW_DAYS = 30
  MOVING_AVG_DAYS = 3
  THRESHOLD_RATIO = 0.5 # 50%

  def initialize(user)
    @user = user
  end

  # Detect spikes and store/update records
  def detect_spikes!
    end_date = Date.yesterday
    start_date = end_date - WINDOW_DAYS.days + 1
    metrics = YoutubeDailyMetric
                .where(user_id: @user.id, analytics_date: start_date..end_date, api_status: 'success')
                .order(:analytics_date)
                .pluck(:analytics_date, :views)

    return if metrics.size < MOVING_AVG_DAYS + 1

    # Build hash for quick lookup
    views_by_date = metrics.to_h

    spikes = []

    metrics.each_with_index do |(date, views), idx|
      # Skip iterations where current or previous-day views are missing
      next if views.nil?
      next if idx < MOVING_AVG_DAYS # need previous 3 days
      prev_views = metrics[(idx - MOVING_AVG_DAYS)...idx].map { |row| row[1].to_i }
      avg_prev = prev_views.sum.to_f / MOVING_AVG_DAYS
      next if avg_prev.zero?

      change_ratio = (views - avg_prev) / avg_prev

      if change_ratio.abs >= THRESHOLD_RATIO
        type = change_ratio.positive? ? 'up' : 'down'
        spikes << { date: date, type: type, views: views, avg: avg_prev }
      end
    end

    spikes.each do |sp|
      begin
        spike_record = YoutubeViewSpike.find_or_initialize_by(user: @user, analytics_date: sp[:date])
        spike_record.spike_type = sp[:type]
        spike_record.video_id = find_video_for_spike(sp[:date])
        spike_record.message = generate_message(sp)
        spike_record.save!
      rescue => e
        Rails.logger.error "Spike record save failed for user ##{@user.id}: #{e.message}\n#{e.backtrace.join("\n")}"
      end
    end
  end

  private

  # Find the most likely video responsible for a spike on a given date
  # Matches videos published within 7 days before the spike date
  def find_video_for_spike(spike_date)
    # Get all YouTube subscriptions for this user
    subscription_ids = @user.subscriptions.where(platform: 'youtube', active: true).pluck(:id)
    return nil if subscription_ids.empty?
    
    # Look for videos published within 7 days before the spike
    # This catches new video releases that could cause view spikes
    date_range = (spike_date - 7.days)..spike_date
    
    video = YoutubeVideo
              .where(subscription_id: subscription_ids)
              .where(published_at: date_range)
              .order(view_count: :desc, published_at: :desc)
              .limit(1)
              .pluck(:video_id)
              .first
    
    video
  end

  def generate_message(sp)
    user_plan = @user.plan_name.to_s.downcase
    unless %w[pro elite].include?(user_plan)
      return "Views #{sp[:type] == 'up' ? 'spiked' : 'dropped'} on #{sp[:date].strftime('%b %d')}. Upgrade to Pro for detailed insight."
    end

    begin
      prompt = <<~PROMPT
        You are an analytics assistant.\nGiven that views #{sp[:type] == 'up' ? 'increased' : 'decreased'} sharply on #{sp[:date]}, write one concise sentence (under 25 words) explaining a likely reason, based on typical YouTube channel behaviour. Avoid speculative language like \"maybe\" or \"could\"; be confident yet concise.
      PROMPT

      api_key = Rails.application.credentials.dig(:openai, :api_key) || ENV['OPENAI_API_KEY']
      client = OpenAI::Client.new(access_token: api_key)
      response = client.chat.completions.create({
        model: "gpt-3.5-turbo",
        messages: [
          { role: "user", content: prompt }
        ]
      })
      insight = response.dig("choices", 0, "message", "content").to_s.strip
      return insight.presence || "Spike insight unavailable"
    rescue => e
      Rails.logger.warn "Spike insight GPT error: #{e.message}\n#{e.backtrace.join("\n")}"
      return "Spike detected, but AI explanation failed"
    end
  end
end 