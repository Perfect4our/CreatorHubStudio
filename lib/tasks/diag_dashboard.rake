namespace :diag do
  desc "Print dashboard readiness inputs for a user. Usage: rake diag:dashboard_status[user_id]"
  task :dashboard_status, [ :user_id ] => :environment do |_, args|
    uid = args[:user_id]&.to_i
    abort "Provide user_id: rake diag:dashboard_status[123]" unless uid && uid > 0

    user = User.find_by(id: uid)
    abort "User not found: #{uid}" unless user

    subs = user.subscriptions
    total_metrics = YoutubeDailyMetric.joins(:subscription)
      .where(subscriptions: { id: subs.select(:id) })
      .where("analytics_date >= ?", 28.days.ago.to_date)
      .count

    last_update = YoutubeDailyMetric.joins(:subscription)
      .where(subscriptions: { id: subs.select(:id) })
      .maximum(:updated_at) || subs.maximum(:last_synced_at)

    critical_jobs = [] # If you have a helper that lists critical jobs, call it here.
    background_jobs = []

    has_data = total_metrics > 0
    puts JSON.pretty_generate({
      user_id: uid,
      subscriptions: subs.pluck(:id, :platform),
      total_metrics_28d: total_metrics,
      last_update: last_update&.iso8601,
      critical_jobs_count: critical_jobs.size,
      background_jobs_count: background_jobs.size,
      has_data: has_data
    })
  end
end
