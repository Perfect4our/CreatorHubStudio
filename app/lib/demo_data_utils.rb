module DemoDataUtils
  # Generate 28-day summary KPIs with stable daily seed
  def generate_demo_kpis
    seed = Date.today.yday
    srand(seed)

    {
      views:       rand(18_000..45_000),
      watch_hours: (rand(900..2_500) / 60.0).round(1),
      subscribers: rand(120..550),
      revenue:     (rand(4_500..12_500) / 100.0).round(2)
    }
  end

  # Generate 48-hour realtime chart points with sine wave + noise
  def generate_demo_48h_points
    base   = rand(300..1_200)
    points = 48.times.map do |h|
      (base + Math.sin(h / 6.0) * base * 0.35 + rand(-100..100)).to_i.clamp(0, Float::INFINITY)
    end
    labels = 48.times.map { |h| "#{h}h" }

    { labels: labels, data: points }
  end

  # Generate live subscriber count with realistic fluctuations
  def generate_live_subscriber_count
    base_time = Time.current
    # Use current minute + second for more frequent updates
    seed = (base_time.hour * 3600 + base_time.min * 60 + base_time.sec) / 10 # Update every 10 seconds
    srand(seed)
    
    base_count = 42_150 # Base subscriber count
    daily_growth = rand(50..200) # Daily growth range
    hourly_variation = rand(-5..15) # Hourly variation
    
    # Add some realistic fluctuation
    current_count = base_count + daily_growth + hourly_variation
    current_count = [current_count, 0].max # Ensure non-negative
    
    current_count
  end

  # Generate enhanced 48-hour views data with hourly bars (like YouTube Studio)
  def generate_demo_48h_hourly_views
    current_time = Time.current
    hours_data = []
    
    # Generate 48 hours of hourly data (from 48 hours ago to now)
    48.times do |i|
      hour_time = current_time - (47 - i).hours
      
      # Use hour-based seed for consistency within the same hour
      seed = hour_time.strftime('%Y%m%d%H').to_i
      srand(seed)
      
      # Base views with daily pattern (higher during peak hours)
      hour_of_day = hour_time.hour
      base_multiplier = case hour_of_day
      when 0..6 then 0.3  # Night - low activity
      when 7..9 then 0.7  # Morning - medium
      when 10..14 then 1.2 # Midday - high
      when 15..18 then 1.0 # Afternoon - medium-high
      when 19..22 then 1.4 # Evening - peak
      when 23 then 0.8    # Late evening - medium
      end
      
             base_views = rand(150..600)
       hourly_views = (base_views * base_multiplier + rand(-50..100)).to_i.clamp(10, Float::INFINITY)
      
      hours_data << {
        hour: hour_time.strftime('%H'),
        views: hourly_views,
        timestamp: hour_time.to_i
      }
    end
    
    {
      labels: hours_data.map { |h| h[:hour] },
      data: hours_data.map { |h| h[:views] },
      timestamps: hours_data.map { |h| h[:timestamp] }
    }
  end

  # Generate enhanced platform stats with live updates
  def generate_demo_platform_stats
    base_time = Time.current
    seed = (base_time.hour * 3600 + base_time.min * 60) / 30 # Update every 30 seconds
    srand(seed)
    
    # Base stats with small random variations for "live" feeling
    {
      'youtube' => {
        views: 78_000 + rand(-500..1_200),
        followers: 1_200 + rand(-2..8)
      },
      'tiktok' => {
        views: 18_000 + rand(-200..800),
        followers: 210 + rand(-1..4)
      },
      'instagram' => {
        views: 4_200 + rand(-100..300),
        followers: 42 + rand(0..2)
      }
    }
  end

  # Generate demo insights for cross-platform analytics
  def generate_demo_insights
    [
      "Your YouTube content performs 4.3x better on weekdays",
      "TikTok engagement peaks between 7-9 PM",
      "Instagram Stories drive 23% more profile visits",
      "Consider posting more short-form content",
      "Your audience is most active on Tuesday evenings"
    ].sample
  end
end

# Make methods available globally
include DemoDataUtils 