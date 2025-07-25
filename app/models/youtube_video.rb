class YoutubeVideo < ApplicationRecord
  belongs_to :subscription

  validates :video_id, presence: true, uniqueness: { scope: :subscription_id }
  validates :title, presence: true
  validates :view_count, :like_count, :comment_count, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true

  def thumbnail_url
    super || "https://via.placeholder.com/320x180?text=YouTube+Video"
  end

  def engagement_rate
    return 0 if view_count.nil? || view_count.zero?
    (( (like_count.to_i + comment_count.to_i) / view_count.to_f ) * 100).round(1)
  end
end 