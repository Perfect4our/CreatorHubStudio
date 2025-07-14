class YoutubeViewSpike < ApplicationRecord
  belongs_to :user

  enum :spike_type, { up: 'up', down: 'down' }

  validates :analytics_date, :spike_type, presence: true
end 