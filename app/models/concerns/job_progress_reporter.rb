# frozen_string_literal: true

# JobProgressReporter - Concern for safely updating SyncSession progress
# Provides centralized methods for tracking job progress and handling errors
module JobProgressReporter
  extend ActiveSupport::Concern

  # Wrap any orchestration step, failing the SyncSession if the block raises.
  def with_session_guard(sync_session_id)
    yield
  rescue => e
    mark_failed!(sync_session_id, e.message)
    Rails.logger.error("[SyncSession #{sync_session_id}] Failure: #{e.class}: #{e.message}\n#{e.backtrace&.first(15)&.join("\n")}")
    raise
  end

  def mark_status!(sync_session_id, new_status)
    ss = SyncSession.find_by(id: sync_session_id)
    return unless ss
    case new_status.to_s
    when "running"   then ss.mark_running!
    when "succeeded" then ss.mark_success!
    when "failed"    then ss.mark_failed!("failed")
    else
      ss.update!(status: new_status.to_s)
    end
  end

  def mark_progress!(sync_session_id, pct)
    ss = SyncSession.find_by(id: sync_session_id)
    return unless ss
    ss.mark_progress!(pct)
  end

  def mark_success!(sync_session_id)
    ss = SyncSession.find_by(id: sync_session_id)
    return unless ss
    ss.mark_success!
  end

  def mark_failed!(sync_session_id, message)
    ss = SyncSession.find_by(id: sync_session_id)
    return unless ss
    ss.mark_failed!(message)
  end

  # Invoke an existing Sidekiq worker *synchronously* (in-process) if available.
  # This avoids waiting for async queues to complete just to flip SyncSession.
  # It is flexible with perform signatures:
  #   perform()
  #   perform(id_param)
  #   perform(id_param, options = {})
  #
  # If the class isn't defined or doesn't have a usable #perform, this is a no-op.
  def invoke_worker_sync(klass_name, id_param: nil, options: {})
    klass = klass_name.safe_constantize
    return false unless klass
    worker = klass.new
    return false unless worker.respond_to?(:perform)

    meth = worker.method(:perform)
    arity = meth.arity # negatives indicate splats; treat as variable

    Rails.logger.info("[invoke_worker_sync] #{klass_name} arity=#{arity} id=#{id_param.inspect} opts=#{options.inspect}")

    case arity
    when 0
      worker.perform
    when 1
      worker.perform(id_param)
    else
      # 2+ args or varargs: pass id_param and options
      worker.perform(id_param, options)
    end
    true
  rescue => e
    Rails.logger.error("[invoke_worker_sync] #{klass_name} failed: #{e.class}: #{e.message}")
    false
  end
end
