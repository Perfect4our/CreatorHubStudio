class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :subscriptions, dependent: :destroy
  has_many :daily_stats, through: :subscriptions
  # Removed: daily_view_trackings (consolidated into youtube_daily_metrics)
  # Removed: tik_tok_videos (TikTok support removed)
  has_many :youtube_daily_metrics, dependent: :destroy
  has_many :youtube_summaries, dependent: :destroy
  has_many :youtube_channel_snapshots, dependent: :destroy
  
  # Sync sessions for OAuth progress tracking
  has_many :sync_sessions, dependent: :destroy
  
  # AI Memory and Strategy Profile associations
  has_many :strategy_profiles, dependent: :destroy
  has_many :user_memories, dependent: :destroy
  has_one :default_strategy_profile, -> { where(is_default: true) }, class_name: 'StrategyProfile'
  
  # Share Links for dashboard sharing
  has_many :share_links, dependent: :destroy
  
  # Phase 4: Multi-account support via polymorphic ConnectedAccount
  has_many :connected_accounts, dependent: :destroy
  has_many :youtube_accounts, dependent: :destroy

  validates :email, presence: true, uniqueness: true
  validates :name, presence: true
  

  
  # Permanent subscription emails (you can add more emails here)
  PERMANENT_SUBSCRIPTION_EMAILS = [
    'perfect4ouryt@gmail.com', # Aden's email - admin access
    # Add more emails as needed
  ].freeze
  
  # Admin emails (you can add more admin emails here)
  ADMIN_EMAILS = [
    'perfect4ouryt@gmail.com', # Aden's email - admin access
    ENV['ADMIN_EMAIL'], # Admin email from environment variable
    # Add more admin emails as needed
  ].compact.freeze
  
  # Check if user has permanent subscription access
  def has_permanent_subscription?
    permanent_subscription? || PERMANENT_SUBSCRIPTION_EMAILS.include?(email.downcase)
  end
  
  # Check if user has admin access
  def admin?
    ADMIN_EMAILS.include?(email.downcase)
  end
  
  # Check if user has any active subscription or permanent access
  def has_active_subscription?
    has_permanent_subscription? || subscriptions.where(active: true).exists? || stripe_subscribed?
  end
  
  # New onboarding helper methods
  def user_has_active_subscription?
    has_active_subscription? || has_free_plan?
  end
  
  def has_free_plan?
    plan_name == 'Free Plan' && subscription_status == 'active'
  end
  
  def has_pro_plan?
    plan_name&.include?('Pro') && subscription_status == 'active'
  end
  
  def has_elite_plan?
    plan_name&.include?('Elite') && subscription_status == 'active'
  end
  
  def needs_subscription_selection?
    !user_has_active_subscription?
  end
  
  # Activate free plan for user
  def activate_free_plan!
    update!(
      subscription_status: 'active',
      plan_name: 'Free Plan',
      current_period_end: nil # Free plans don't expire
    )
    
    # Create a subscription record for consistency
    subscriptions.create!(
      platform: 'free',
      active: true,
      auth_token: 'free_plan_token',
      channel_id: "free_#{id}",
      account_name: 'Free Plan',
      account_username: email.split('@').first
    )
  end
  

  
  # Stripe subscription methods
  def stripe_subscribed?
    # Check if the fields exist in the database first
    return false unless respond_to?(:subscription_status) && respond_to?(:current_period_end)
    
    subscription_status.present? && subscription_status == 'active' && current_period_end&.future?
  end
  
  def stripe_subscription_expired?
    current_period_end&.past?
  end
  
  def subscription_days_remaining
    return nil unless current_period_end
    ((current_period_end - Time.current) / 1.day).round
  end
  
  def create_stripe_customer
    return stripe_customer_id if stripe_customer_id.present?
    
    # Skip if Stripe is not properly configured
    if Stripe.api_key.include?('placeholder')
      Rails.logger.warn "Skipping Stripe customer creation - API key not configured"
      return nil
    end
    
    customer = Stripe::Customer.create({
      email: email,
      name: name,
      metadata: {
        user_id: id
      }
    })
    
    update!(stripe_customer_id: customer.id)
    customer.id
  rescue Stripe::StripeError => e
    Rails.logger.error "Failed to create Stripe customer: #{e.message}"
    nil
  end
  
  def stripe_customer
    return nil unless stripe_customer_id
    return nil if Stripe.api_key.include?('placeholder')
    
    @stripe_customer ||= Stripe::Customer.retrieve(stripe_customer_id)
  rescue Stripe::StripeError => e
    Rails.logger.error "Failed to retrieve Stripe customer: #{e.message}"
    nil
  end
  
  def stripe_subscriptions
    return [] unless stripe_customer_id
    return [] if Stripe.api_key.include?('placeholder')
    
    Stripe::Subscription.list(customer: stripe_customer_id)
  rescue Stripe::StripeError => e
    Rails.logger.error "Failed to retrieve Stripe subscriptions: #{e.message}"
    []
  end
  
  def update_subscription_from_stripe(stripe_subscription)
    update!(
      subscription_status: stripe_subscription.status,
      current_period_end: Time.at(stripe_subscription.current_period_end),
      plan_name: stripe_subscription.items.data.first&.price&.nickname || 'Unknown Plan'
    )
  end

  def first_time_billing_viewer?
    billing_viewed_at.nil?
  end

  def billing_viewed_recently?
    billing_viewed_at&.> 1.hour.ago
  end

  def should_show_subscription_status?
    # Show if user has never acknowledged their subscription status
    # This ensures it shows on first login but gets hidden after interaction
    subscription_status_acknowledged_at.nil?
  end

  def acknowledge_subscription_status!
    update!(subscription_status_acknowledged_at: Time.current)
  end

  # PostHog recording management methods
  def get_posthog_recordings(limit: 10)
    PosthogService.get_user_recordings(user_id: id, limit: limit)
  end

  def manage_posthog_recordings(max_recordings: 5)
    PosthogService.manage_user_recordings(user_id: id, max_recordings: max_recordings)
  end

  def schedule_recording_cleanup
    ManagePosthogRecordingsJob.schedule_for_user(user_id: id)
  end

  def recording_count
    get_posthog_recordings.length
  rescue
    0
  end

  def needs_recording_cleanup?(max_recordings: 5)
    recording_count > max_recordings
  end
  
  # Multi-Channel YouTube Support Methods
  def youtube_channels
    subscriptions.active.where(platform: 'youtube').order(:account_name)
  end
  
  def youtube_channels_count
    youtube_channels.count
  end
  
  def has_multiple_youtube_channels?
    youtube_channels_count > 1
  end

  # Check if background jobs are running for any of the user's YouTube channels
  def youtube_jobs_running?
    Rails.logger.info "[User::JobsRunning] 🔍 Checking jobs status for user #{id}"
    
    unless youtube_channels.any?
      Rails.logger.info "[User::JobsRunning]   No YouTube channels - returning false"
      return false
    end
    
    # 1. Check if any subscriptions still need initial jobs enqueued
    subscriptions_needing_jobs = youtube_channels.where(initial_jobs_enqueued: false)
    if subscriptions_needing_jobs.any?
      Rails.logger.info "[User::JobsRunning]   Found #{subscriptions_needing_jobs.count} subscriptions needing initial jobs - returning true"
      return true
    end
    
    # 2. Check if there are active Sidekiq jobs for this user's subscriptions
    subscription_ids = youtube_channels.pluck(:id)
    active_jobs = check_active_sidekiq_jobs(subscription_ids)
    
    Rails.logger.info "[User::JobsRunning]   active_sidekiq_jobs=#{active_jobs} for subscriptions #{subscription_ids}"
    
    if active_jobs > 0
      Rails.logger.info "[User::JobsRunning]   Found #{active_jobs} running jobs - returning true"
      return true
    end
    
    # 3. Check if subscriptions were recently synced (jobs just completed)
    most_recent_sync = youtube_channels.where.not(last_synced_at: nil).maximum(:last_synced_at)
    if most_recent_sync && most_recent_sync > 2.minutes.ago
      Rails.logger.info "[User::JobsRunning]   Recent sync detected: #{most_recent_sync} (#{((Time.current - most_recent_sync) / 60.0).round(1)} minutes ago)"
      Rails.logger.info "[User::JobsRunning]   Jobs likely just completed - returning false"
      return false
    end
    
    # 4. Check if subscriptions are newly created and might have jobs queued/running
    newest_subscription_created_at = youtube_channels.minimum('created_at')
    age_minutes = newest_subscription_created_at ? (Time.current - newest_subscription_created_at) / 60.0 : nil
    subscription_is_new = newest_subscription_created_at.nil? || Time.current - newest_subscription_created_at < 10.minutes
    
    Rails.logger.info "[User::JobsRunning]   newest_subscription_age=#{age_minutes&.round(1)} minutes"
    Rails.logger.info "[User::JobsRunning]   subscription_is_new=#{subscription_is_new} (threshold: 10 minutes)"
    
    if subscription_is_new
      # For new subscriptions, check if we have data records for the newest subscription specifically
      newest_subscription = youtube_channels.order(:created_at).last
      subscription_has_records = YoutubeDailyMetric
        .where(subscription_id: newest_subscription.id)
        .where('analytics_date >= ?', 7.days.ago)
        .exists?
      subscription_views = YoutubeDailyMetric
        .where(subscription_id: newest_subscription.id)
        .where('analytics_date >= ?', 7.days.ago)
        .sum(:views)
      
      Rails.logger.info "[User::JobsRunning]   newest_subscription_has_records=#{subscription_has_records} (#{subscription_views} total views for subscription #{newest_subscription.id})"
      
      unless subscription_has_records
        Rails.logger.info "[User::JobsRunning]   New subscription without any data records - returning true"
        return true
      end
    end
    
    Rails.logger.info "[User::JobsRunning]   No running jobs detected - returning false"
    false
  end
  
  private
  
  # Check for active Sidekiq jobs related to this user's YouTube subscriptions
  def check_active_sidekiq_jobs(subscription_ids)
    require 'sidekiq/api'
    
    active_job_count = 0
    
    # Check default queue for YouTube jobs with our subscription IDs
    queue = Sidekiq::Queue.new('default')
    queue.each do |job|
      if youtube_job_for_user?(job, subscription_ids)
        active_job_count += 1
        Rails.logger.info "[User::JobsRunning]     Found queued job: #{job.klass} for subscription #{job.args.first}"
      end
    end
    
    # Check currently processing jobs
    workers = Sidekiq::Workers.new
    workers.each do |process_id, thread_id, work|
      # Handle different Sidekiq versions
      job = case work
            when Hash
              work['payload'] || work
            when Sidekiq::Work
              work.job
            else
              work
            end
      
      if job && youtube_job_for_user_payload?(job, subscription_ids)
        active_job_count += 1
        Rails.logger.info "[User::JobsRunning]     Found processing job: #{job['class']} for subscription #{job['args']&.first}"
      end
    end
    
    active_job_count
  rescue => e
    Rails.logger.warn "[User::JobsRunning] Failed to check Sidekiq jobs: #{e.message}"
    0
  end
  
  # Check if a Sidekiq job is a YouTube job for our subscriptions
  def youtube_job_for_user?(job, subscription_ids)
    youtube_job_classes = ['FetchYoutubeVideosJob', 'FetchYoutubeAnalyticsJob', 'YoutubeViewSnapshotJob', 'GenerateDailyViewTrackingJob']
    youtube_job_classes.include?(job.klass) && 
      job.args.first.is_a?(Integer) && 
      subscription_ids.include?(job.args.first)
  end
  
  # Check if a job payload is a YouTube job for our subscriptions
  def youtube_job_for_user_payload?(payload, subscription_ids)
    youtube_job_classes = ['FetchYoutubeVideosJob', 'FetchYoutubeAnalyticsJob', 'YoutubeViewSnapshotJob', 'GenerateDailyViewTrackingJob']
    youtube_job_classes.include?(payload['class']) && 
      payload['args']&.first.is_a?(Integer) && 
      subscription_ids.include?(payload['args'].first)
  end

  # YouTube Analytics Integration Methods
  def total_views_last_28_days
    return 0 unless subscriptions.active.where(platform: 'youtube').exists?
    
    # Use YoutubeDailyMetric for accurate analytics data
    end_date = Date.yesterday # YouTube API has 1-2 day delay
    start_date = end_date - 27.days
    
    total_views = youtube_daily_metrics
                    .where(analytics_date: start_date..end_date, api_status: 'success')
                    .sum(:views)
    
    # Fallback to DailyViewTracking if no analytics data
    if total_views.zero?
      youtube_subscription = subscriptions.active.find_by(platform: 'youtube')
      if youtube_subscription
        latest_metrics = youtube_subscription.youtube_daily_metrics
                                            .where(analytics_date: start_date..end_date)
                                            .order(:analytics_date)
                                            .last
        
        total_views = latest_metrics&.views || 0
      end
    end
    
    total_views
  end

  def youtube_connected?
    subscriptions.active.where(platform: 'youtube').exists?
  end

  # Allow name to be updated through Devise
  # Optimized authentication query - single database call instead of double where() chain
  def self.find_for_database_authentication(warden_conditions)
    conditions = warden_conditions.dup
    if login = conditions.delete(:login)
      # Use case-insensitive email lookup for login
      where(["lower(email) = :value", { value: login.downcase }]).first
    elsif conditions.has_key?(:email)
      where(conditions.to_h).first
    end
  end
  
  # Default scope to exclude deleted users
  scope :active, -> { where(deleted_at: nil) }
  
  
  public

  
  private
  
end
