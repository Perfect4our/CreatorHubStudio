class YoutubeChannelStat < ApplicationRecord
  belongs_to :user

  validates :channel_id, presence: true
  validates :fetched_at, presence: true

  scope :recent, -> { order(fetched_at: :desc) }
end 