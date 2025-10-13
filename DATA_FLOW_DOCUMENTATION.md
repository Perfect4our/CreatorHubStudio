# KPI & Chart Data Flow Documentation

## Overview
This document explains how data flows from the database to both the KPI summary cards and the Views Over Time chart, ensuring consistency between them.

---

## Data Source: `YoutubeDailyMetric` Table

Both the chart and KPIs use the **same consolidated table**: `youtube_daily_metrics`

### Key Fields:
- `analytics_date`: The date for this metric
- `views`: Total views for that day
- `watch_time_hours`: Watch time in hours
- `watch_time_minutes`: Watch time in minutes
- `subscribers`: Net subscriber change
- `revenue`: Estimated revenue
- `api_status`: Data status (`'success'`, `'estimated'`, `'missing'`)
- `subscription_id`: Which channel this belongs to

### Data Types:
1. **Real Data** (`api_status: 'success'`): From YouTube Analytics API
2. **Estimated Data** (`api_status: 'estimated'`): Conservative estimates for recent days (YouTube has 2-day delay)
3. **Missing Data** (`api_status: 'missing'`): No data available

---

## Chart Data Flow

### 1. Frontend Request
```javascript
// views_chart_controller.js
fetch('/api/realtime/charts?timeRange=28&channels=all')
```

### 2. API Endpoint
**File**: `app/controllers/api/realtime_controller.rb`  
**Method**: `charts` → `fetch_chart_data`

```ruby
def fetch_chart_data(timeframe_days, channel_ids = nil)
  # Query date range
  full_end_date = Date.current
  full_start_date = full_end_date - (timeframe_days - 1).days
  
  # Fetch ALL metrics (real + estimated)
  metrics = YoutubeDailyMetric.joins(:subscription)
                              .where(subscriptions: { id: subscriptions.pluck(:id) })
                              .where(analytics_date: full_start_date..full_end_date)
                              .order(:analytics_date)
  
  # Group by date and sum across channels
  daily_totals = {}
  daily_estimated = {}
  
  metrics.each do |metric|
    date = metric.analytics_date
    daily_totals[date] ||= 0
    daily_totals[date] += (metric.views || 0)
    
    # Mark as estimated if ANY metric has estimated status
    is_estimated = metric.api_status.in?(['estimated', 'missing'])
    daily_estimated[date] = true if is_estimated
  end
  
  # Return formatted data
  {
    metrics: metrics_array, # Array of {date, views, estimated}
    summary: {
      total_views: daily_totals.values.sum,
      avg_daily_views: daily_totals.values.sum / [daily_totals.size, 1].max,
      period_days: timeframe_days,
      estimated_count: estimated_count
    }
  }
end
```

### 3. Chart Rendering
**File**: `app/javascript/controllers/views_chart_controller.js`  
**Method**: `transformDataForChart`

- Separates data into two datasets: "Views" (real) and "Estimated Views"
- Real data: Solid line with blue/purple glow
- Estimated data: Dashed line with green/cyan glow
- Both use 50% opacity gradients for natural blending

---

## KPI Data Flow

### 1. Server-Side Calculation
**File**: `app/controllers/pages_controller.rb`  
**Method**: `load_dashboard_data` (lines 633-775)

```ruby
# For each subscription (channel):
@subscriptions.each do |subscription|
  if subscription.platform == 'youtube'
    # STEP 1: Get chart data (includes estimated views)
    chart_data_with_estimates = YoutubeDailyMetricsService
      .get_last_28_days_with_estimates_for_subscription(subscription)
    
    # STEP 2: Sum views from chart data (includes estimated)
    period_views = calculate_total_views_from_chart_data(chart_data_with_estimates)
    
    # STEP 3: Get other metrics from database
    youtube_metrics = YoutubeDailyMetric.where(
      subscription_id: subscription.id,
      analytics_date: @range_start..@range_end
    )
    
    # Watch time, subscribers, revenue from real data only
    period_watch_hours = (youtube_metrics.sum(:watch_time_minutes) / 60.0).round(1)
    period_revenue = youtube_metrics.sum(:revenue)
    period_subs = last_metric.subscribers - first_metric.subscribers
    
    # Accumulate totals
    total_views += period_views
    total_watch_hours += period_watch_hours
    total_subs += period_subs
    total_revenue += period_revenue
  end
end

# Build KPI hash
@kpi = {
  views:       total_views.to_i,           # Includes estimated views ✓
  watch_hours: total_watch_hours.round(1), # Real data only
  subs:        total_subs.to_i,            # Real data only
  revenue:     total_revenue.round(2)      # Real data only
}
```

### 2. View Rendering
**File**: `app/views/pages/_kpi_bar.html.erb`

```erb
<div data-controller="realtime-kpi">
  <!-- Views Card -->
  <div class="kpi-value"><%= number_with_delimiter(@kpi[:views]) %></div>
  
  <!-- Watch Time Card -->
  <div class="kpi-value"><%= number_with_precision(@kpi[:watch_hours], precision: 1) %>h</div>
  
  <!-- Subscribers Card -->
  <div class="kpi-value">+<%= number_with_delimiter(@kpi[:subs]) %></div>
  
  <!-- Revenue Card -->
  <div class="kpi-value">$<%= number_with_precision(@kpi[:revenue], precision: 2) %></div>
</div>
```

---

## Data Consistency

### ✅ What's Consistent:
1. **Views Total**: KPIs use `calculate_total_views_from_chart_data` which sums ALL views (real + estimated), matching the chart
2. **Date Range**: Both use the same date range (28 days by default)
3. **Data Source**: Both query `YoutubeDailyMetric` table
4. **Multi-Channel Support**: Both sum across selected channels

### ⚠️ Important Notes:
1. **KPI Views Include Estimates**: The total views KPI includes estimated data for consistency with the chart
2. **Other KPIs Use Real Data Only**: Watch time, subscribers, and revenue DO NOT include estimated data (safer approach)
3. **API Endpoint vs Server-Side**: 
   - Chart uses API endpoint (async, client-side)
   - KPIs calculated server-side (initial page load)
   - Both use the same underlying logic

---

## How Estimated Data Works

### 1. Data Creation
**File**: `app/jobs/fetch_youtube_analytics_job.rb`  
**Method**: `create_estimated_recent_metrics`

```ruby
# Called after fetching real analytics
# Creates estimated records for yesterday and today
def create_estimated_recent_metrics(subscription, start_date, end_date)
  # Calculate conservative estimate (70% of historical median)
  historical_metrics = YoutubeDailyMetric
    .where(subscription_id: subscription.id, api_status: 'success')
    .where('analytics_date >= ?', start_date - 7.days)
    .order(analytics_date: :desc)
    .limit(7)
  
  median_views = calculate_median(historical_metrics.map(&:views))
  estimated_views = (median_views * 0.7).round
  
  # Create estimated records for recent dates
  (start_date..end_date).each do |date|
    YoutubeDailyMetric.find_or_initialize_by(
      subscription_id: subscription.id,
      analytics_date: date
    ).update(
      views: estimated_views,
      api_status: 'estimated',
      # ... other fields
    )
  end
end
```

### 2. Visual Distinction
- **Chart**: Dashed line with different color (green/cyan) for estimated data
- **KPIs**: No visual distinction (total includes estimates)

---

## Ensuring Data Stays in Sync

### Best Practices:

1. **Always Query Same Date Range**
   ```ruby
   # Both should use:
   full_end_date = Date.current
   full_start_date = full_end_date - (timeframe_days - 1).days
   ```

2. **Include Estimated Data in Views**
   ```ruby
   # Don't filter out estimated data for views:
   metrics.each do |metric|
     total_views += metric.views # Include ALL views
   end
   ```

3. **Mark Estimated Status**
   ```ruby
   # Always track which data is estimated:
   is_estimated = metric.api_status.in?(['estimated', 'missing'])
   ```

4. **Use Same Service Method**
   ```ruby
   # Both should use:
   YoutubeDailyMetricsService.get_last_28_days_with_estimates_for_subscription
   ```

---

## API Endpoints Summary

### 1. `/api/realtime/charts`
**Purpose**: Chart data (views over time)  
**Returns**:
```json
{
  "success": true,
  "data": {
    "metrics": [
      {"date": "2025-10-01", "views": 26, "label": "10/01", "estimated": false},
      {"date": "2025-10-06", "views": 12, "label": "10/06", "estimated": true}
    ],
    "summary": {
      "total_views": 505,
      "avg_daily_views": 18,
      "period_days": 28,
      "estimated_count": 2
    }
  }
}
```

### 2. `/api/realtime/kpis`
**Purpose**: Alternative KPI endpoint (not currently used in main dashboard)  
**Returns**:
```json
{
  "data": {
    "views": 505,
    "subscribers": 12,
    "revenue": 4.53,
    "watch_time": 33.5
  }
}
```

---

## Potential Issues & Solutions

### Issue 1: KPI Shows Different Total Than Chart
**Cause**: Different date ranges or filtering logic  
**Solution**: Ensure both use same date range and include estimated data

### Issue 2: Estimated Data Not Showing
**Cause**: Job hasn't run or estimation logic failed  
**Solution**: 
1. Check `FetchYoutubeAnalyticsJob` ran successfully
2. Verify `api_status` field is set correctly
3. Check logs for estimation errors

### Issue 3: KPI Counts Real + Estimated, User Confused
**Cause**: No visual indicator in KPI that estimates are included  
**Solution**: Consider adding badge or note: "Includes 2 days estimated"

---

## Recommended Improvements

1. **Add Estimated Count to KPIs**
   ```erb
   <div class="kpi-card">
     <div class="kpi-value"><%= number_with_delimiter(@kpi[:views]) %></div>
     <% if @kpi[:estimated_count] > 0 %>
       <small class="text-muted">Includes <%= @kpi[:estimated_count] %> days estimated</small>
     <% end %>
   </div>
   ```

2. **Use API Summary for KPIs**
   Instead of server-side calculation, fetch from same API as chart:
   ```javascript
   // Update KPIs when chart data loads
   const summary = chartData.summary
   updateKPI('views', summary.total_views)
   ```

3. **Add Timestamp to KPIs**
   Show when data was last updated to set expectations

4. **Real-Time Updates**
   Currently KPIs only update on page load; consider polling API for updates

---

## Testing the Data Flow

### 1. Verify Database Has Data
```ruby
rails console

user = User.first
subscription = user.subscriptions.first

# Check for real data
real_metrics = YoutubeDailyMetric.where(
  subscription_id: subscription.id,
  api_status: 'success'
).count

# Check for estimated data
estimated_metrics = YoutubeDailyMetric.where(
  subscription_id: subscription.id,
  api_status: 'estimated'
).count

puts "Real: #{real_metrics}, Estimated: #{estimated_metrics}"
```

### 2. Check API Response
```bash
# In browser console:
fetch('/api/realtime/charts?timeRange=28')
  .then(r => r.json())
  .then(data => {
    console.log('Total views:', data.data.summary.total_views)
    console.log('Estimated count:', data.data.summary.estimated_count)
  })
```

### 3. Compare KPI vs Chart
```javascript
// In browser console:
const kpiViews = parseInt(document.querySelector('.kpi-value').textContent.replace(/,/g, ''))
const chartTotal = chartInstance.data.datasets.reduce((sum, ds) => 
  sum + ds.data.filter(v => v !== null).reduce((a, b) => a + b, 0), 0
)
console.log('KPI Views:', kpiViews)
console.log('Chart Total:', chartTotal)
console.log('Match:', kpiViews === Math.round(chartTotal))
```

---

## Summary

✅ **Current State**:
- KPIs and chart use same data source (`YoutubeDailyMetric`)
- Both include estimated views in totals
- Chart visually distinguishes estimated data (dashed line)
- Server-side KPI calculation matches client-side chart rendering

🎯 **Key Takeaway**:
The data flow is consistent! Both KPIs and chart:
1. Query `YoutubeDailyMetric` for the same date range
2. Include estimated data in view totals
3. Sum across all selected channels
4. Use the same underlying service methods

The main difference is **timing**: KPIs calculated on page load (server-side), chart fetched async (client-side API).

