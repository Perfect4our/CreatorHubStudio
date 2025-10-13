# script/dev_youtube_analytics_fetch_test.rb
# Usage: bin/rails runner script/dev_youtube_analytics_fetch_test.rb
subscription = Subscription.find(33)
user         = subscription.user
service      = YoutubeService.new(subscription)

start_date = Date.parse("2025-06-23")
end_date   = Date.parse("2025-07-20")

puts "[YT::Dev] Fetching raw analytics for subscription #{subscription.id} (#{start_date}..#{end_date})"
success = service.fetch_and_store_analytics_data(start_date, end_date)

if success
  puts "✅ Raw analytics stored in youtube_analytics_data"
else
  puts "⚠️ Raw analytics fetch failed — check API scopes or channel"
  exit 1
end

puts "[YT::Dev] Running daily metrics pipeline (last 28 days ending 2 days ago)"
metrics = YoutubeDailyMetricsService.new(user).call
puts "[YT::Dev] Daily Metrics Summary:"
metrics.each do |m|
  puts "  #{m.analytics_date}: views=#{m.views.inspect}, status=#{m.api_status}"
end
