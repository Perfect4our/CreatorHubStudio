namespace :test do
  desc "Run YouTube analytics sync for the first user"
  task run_youtube_jobs: :environment do
    user = User.joins(:subscriptions).merge(Subscription.active.where(platform: 'youtube')).first
    if user
      puts "Running analytics sync for: #{user.email} (##{user.id})"
      YoutubeDailyMetricsService.new(user).call
      puts "✅ Done."
    else
      puts "No user with active YouTube subscription found."
    end
  end
end 