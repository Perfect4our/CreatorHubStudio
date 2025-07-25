module PagesHelper
  # Helper for displaying demo KPI trend tooltips
  def demo_kpi_trend_tooltip(kpi, delta)
    return '' unless demo_mode?
    if delta.nil? || delta == 0
      "This is within your typical range."
    elsif delta > 0
      "This is #{delta}% higher than your typical range. Great job!"
    else
      "This is #{delta.abs}% lower than your last 28 days. Try uploading more often."
    end
  end

  # Returns interpolation for 48-hour demo chart: {labels: [...], data: [...]} for user 1
  def demo_recent_views_48hr(trackings)
    return { labels: [], data: [] } unless trackings.size >= 2
    prev = trackings[-2].total_views.to_f
    latest = trackings[-1].total_views.to_f
    step = (latest - prev) / 47.0

    data = (0..47).map { |i| (prev + (step * i)).round }
    labels = (0..47).map { |i| "#{i}h" }
    { labels: labels, data: data }
  end

  # returns consistent-looking but deterministic demo numbers for a given date range
  def demo_kpis_for(range_key, start_date, end_date)
    days = (end_date - start_date).to_i + 1

    # simple per-day baselines
    views_per_day       = 3_600
    watch_hours_per_day = 28
    subs_per_day        = 50
    revenue_per_day     = 30.5

    # scale by days, then add a little random noise
    {
      views:        (views_per_day  * days + rand(0..2_000)).round,
      watch_hours:  ((watch_hours_per_day * days) + rand * 5).round(1),
      subs:         (subs_per_day   * days + rand(-10..25)).round,
      revenue:      ((revenue_per_day * days)  + rand * 12).round(2)
    }
  end

  # Convert internal range key to a human-friendly label
  def time_range_label(key)
    case key
    when :last_7    then 'Last 7 Days'
    when :last_28   then 'Last 28 Days'
    when :last_90   then 'Last 90 Days'
    when :last_365  then 'Last 365 Days'
    when :y2025     then 'Year 2025'
    when :y2024     then 'Year 2024'
    else
      'Last 28 Days'
    end
  end
end
