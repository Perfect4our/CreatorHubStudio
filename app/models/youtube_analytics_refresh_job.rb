class YoutubeAnalyticsRefreshJob < ApplicationRecord
  belongs_to :user

  validates :status, presence: true, inclusion: { in: %w[pending success failed no_new_data] }
  validates :user_id, presence: true

  scope :recent, -> { where('created_at > ?', 1.day.ago) }
  scope :pending, -> { where(status: 'pending') }
  scope :completed, -> { where(status: %w[success failed no_new_data]) }

  def self.create_for_user(user)
    create!(
      user: user,
      status: 'pending',
      message: 'Job started'
    )
  end

  def mark_success(message = 'Refresh completed successfully')
    update!(
      status: 'success',
      message: message
    )
  end

  def mark_failed(message = 'Refresh failed')
    update!(
      status: 'failed',
      message: message
    )
  end

  def mark_no_new_data(message = 'No new data available')
    update!(
      status: 'no_new_data',
      message: message
    )
  end

  def completed?
    %w[success failed no_new_data].include?(status)
  end
end 