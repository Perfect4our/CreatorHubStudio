# lib/tasks/sync_youtube_analytics.rake
namespace :sync do
  desc "Enqueue SyncYoutubeAnalyticsJob to fetch and cache YouTube analytics data"
  task youtube_analytics: :environment do
    SyncYoutubeAnalyticsJob.perform_later
    puts "Enqueued SyncYoutubeAnalyticsJob"
  end
end 