#!/usr/bin/env ruby
# Usage: bin/rails runner script/refresh_youtube_tokens.rb

puts 'Manual refresh of YouTube tokens…'
RefreshYoutubeTokensJob.new.perform
puts 'Completed.' 