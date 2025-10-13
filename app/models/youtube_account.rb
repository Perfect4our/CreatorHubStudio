# frozen_string_literal: true

# YoutubeAccount - YouTube-specific connected account with encrypted tokens
# Purpose: Store Google tokens securely using STI from ConnectedAccount
class YoutubeAccount < ConnectedAccount
  # Encrypt tokens at rest using Active Record Encryption
  encrypts :access_token
  encrypts :refresh_token

  # Some grants may not return a refresh_token
  validates :refresh_token, allow_nil: true, length: { maximum: 4096 }
  validates :access_token, allow_nil: true, length: { maximum: 4096 }

  # Set platform automatically
  before_validation :set_platform, on: :create

  # Alias external_uid to google_uid for backward compatibility
  alias_attribute :google_uid, :external_uid

  private

  def set_platform
    self.platform = "youtube"
  end
end


