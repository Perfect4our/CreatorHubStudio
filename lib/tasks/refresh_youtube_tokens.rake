namespace :youtube do
  desc 'Manually refresh all YouTube tokens'
  task refresh_tokens: :environment do
    puts 'Running manual YouTube token refresh…'
    RefreshYoutubeTokensJob.new.perform
    puts 'Done.'
  end
end 