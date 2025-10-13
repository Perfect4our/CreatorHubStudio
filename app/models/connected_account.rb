# frozen_string_literal: true

# ConnectedAccount - Base model for all platform connections (YouTube, TikTok, etc.)
# Purpose: Polymorphic foundation using STI for multi-platform support
class ConnectedAccount < ApplicationRecord
  belongs_to :user
  
  validates :platform, presence: true
  validates :user_id, presence: true

  # String-backed enum for flexibility and explicit states
  enum :connection_state, {
    disconnected: "disconnected",
    connecting:   "connecting",
    connected:    "connected",
    error:        "error"
  }, prefix: :state

  scope :active, -> { where("expires_at IS NOT NULL AND expires_at > ?", Time.current) }
  scope :for_user, ->(user) { where(user_id: user.is_a?(User) ? user.id : user) }
  scope :youtube, -> { where(type: "YoutubeAccount") }

  # Returns true when expiration is close, to drive proactive refreshers
  def token_expiring_soon?(threshold: 5.minutes)
    return true if expires_at.blank?
    Time.current >= (expires_at - threshold)
  end
end

