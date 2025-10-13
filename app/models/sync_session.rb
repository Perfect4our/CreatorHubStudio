# SyncSession Model - Single source of truth for post-OAuth sync state
# Tracks the progress of data synchronization after OAuth completion
class SyncSession < ApplicationRecord
  belongs_to :user

  STATUSES = %w[queued running succeeded failed].freeze

  validates :provider, presence: true
  validates :status, presence: true, inclusion: { in: STATUSES }
  validates :progress, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }

  # Convenience mutators with safety clamps
  def mark_running!
    update!(status: "running", started_at: Time.current) if status == "queued"
  end

  def mark_progress!(pct)
    pct_i = [ [ pct.to_i, 0 ].max, 100 ].min
    update!(progress: pct_i)
  end

  def mark_success!
    update!(status: "succeeded", progress: 100, finished_at: Time.current)
  end

  def mark_failed!(message)
    update!(status: "failed", error: message.to_s, finished_at: Time.current)
  end

  # Convenience query methods
  def queued?
    status == "queued"
  end

  def running?
    status == "running"
  end

  def succeeded?
    status == "succeeded"
  end

  def failed?
    status == "failed"
  end

  def finished?
    succeeded? || failed?
  end
end
