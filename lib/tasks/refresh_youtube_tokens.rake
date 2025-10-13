namespace :youtube do
  desc "Manually refresh all YouTube tokens"
  task refresh_tokens: :environment do
    puts "Running manual YouTube token refresh\u2026"
    RefreshYoutubeTokensJob.new.perform
    puts "Done."
  end
end
