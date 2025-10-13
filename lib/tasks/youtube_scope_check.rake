namespace :subscriptions do
  desc "Print YouTube subscriptions missing analytics scope"
  task missing_yt_scopes: :environment do
    Subscription.where(platform: "youtube").find_each do |sub|
      if sub.missing_youtube_analytics_scope?
        puts "User #{sub.user_id} needs to reconnect YouTube account to grant all scopes."
      end
    end
  end
end
