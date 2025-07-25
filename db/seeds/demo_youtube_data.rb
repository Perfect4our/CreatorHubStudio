# db/seeds/demo_youtube_data.rb

puts "🧹 Clearing old YouTube analytics for user #1..."

user = User.find_by(id: 1)
unless user
  puts "❌ User not found!"
  exit
end

# Find the YouTube subscription
subscription = user.subscriptions.find_by(platform: "youtube")
unless subscription
  puts "⚠️ No YouTube subscription found for user ##{user.id}. Creating one..."
  subscription = user.subscriptions.create!(
    platform: "youtube",
    account_name: "Demo Channel",
    account_username: "demo_yt",
    channel_id: "demo_channel_123",
    active: true
  )
end

# Delete all previous analytics for this subscription
DailyViewTracking.where(subscription_id: subscription.id).delete_all

puts "✅ Cleared old DailyViewTracking records."

# Inject 28 days of demo data
puts "📊 Inserting demo YouTube analytics..."
start_date = 27.days.ago.to_date

28.times do |i|
  date = start_date + i
  DailyViewTracking.create!(
    subscription_id: subscription.id,
    tracked_date: date,
    total_views: 1000 + rand(500..5000),
    daily_view_gain: rand(100..1000),
    total_subscribers: 500 + rand(1..5) * i,
    daily_subscriber_gain: rand(-5..3),
    estimated_revenue: rand(0.5..3.0).round(2),
    platform: "youtube"
  )
end

puts "✅ Injected new YouTube analytics for user ##{user.id}!"