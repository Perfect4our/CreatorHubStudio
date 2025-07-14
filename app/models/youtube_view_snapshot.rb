class YoutubeViewSnapshot < ApplicationRecord
  belongs_to :user

  validates :snapshot_date, :total_views, :source, presence: true
  validates :source, inclusion: { in: %w[data_api analytics_api] }
  validates :total_views, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Returns true if this snapshot is an estimate (from Data API)
  def estimated?
    source == 'data_api'
  end
end 