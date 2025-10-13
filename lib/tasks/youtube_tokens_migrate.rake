# frozen_string_literal: true

# Token migration task
# Purpose: Migrate legacy Subscription tokens to YoutubeAccount with encryption.
# Usage: DRY_RUN=1 bundle exec rake youtube:migrate_tokens_to_youtube_accounts

namespace :youtube do
  desc "Migrate legacy Subscription tokens to YoutubeAccount (DRY_RUN=1 for no writes)"
  task migrate_tokens_to_youtube_accounts: :environment do
    dry = ENV["DRY_RUN"].to_s == "1"
    migrated = 0

    if defined?(Subscription)
      Subscription.where.not(auth_token: nil).find_each do |s|
        next unless s.user_id

        acct = YoutubeAccount.find_or_initialize_by(user_id: s.user_id, google_uid: s.try(:google_account_id))
        acct.access_token  ||= s.auth_token
        acct.refresh_token ||= s.refresh_token
        acct.expires_at    ||= (s.respond_to?(:expires_at) ? s.expires_at : nil)
        acct.scope         ||= (s.respond_to?(:scope) ? s.scope : nil)
        acct.connection_state ||= "connecting"

        if dry
          puts "[DRY] would migrate sub##{s.id} -> acct user=#{s.user_id}"
        else
          acct.save!
          migrated += 1
        end
      end
    else
      puts "No Subscription model found"
    end

    puts dry ? "[DRY] done" : "migrated=#{migrated}"
  end
end
