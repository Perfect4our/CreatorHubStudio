class YoutubeDailyMetric < ApplicationRecord
  belongs_to :user

  enum :api_status, { pending: 0, success: 1, missing: 2, errored: 3, estimated: 4 }

  validates :analytics_date, presence: true
  validates :api_status, presence: true

  # Public: Retrieve the last 28 days of metrics for a given user, ending on end_date (default yesterday).
  # Returns an Array of YoutubeDailyMetric ordered from oldest to newest.
  def self.get_last_28_days(user:, end_date: Date.yesterday)
    where(user: user)
      .where('analytics_date <= ?', end_date)
      .order(analytics_date: :desc)
      .limit(28)
      .reverse
  end
end 