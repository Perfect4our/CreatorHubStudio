class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :subscriptions, dependent: :destroy
  has_many :daily_stats, through: :subscriptions
  has_many :daily_view_trackings, through: :subscriptions
  has_many :tik_tok_videos, through: :subscriptions
  has_many :youtube_daily_metrics, dependent: :destroy
  has_many :youtube_channel_stats, dependent: :destroy
  has_many :youtube_summaries, dependent: :destroy
  
  # AI Memory and Strategy Profile associations
  has_many :strategy_profiles, dependent: :destroy
  has_many :user_memories, dependent: :destroy
  has_one :default_strategy_profile, -> { where(is_default: true) }, class_name: 'StrategyProfile'

  validates :email, presence: true, uniqueness: true
  validates :name, presence: true
  

  
  # Permanent subscription emails (you can add more emails here)
  PERMANENT_SUBSCRIPTION_EMAILS = [
    'perfect4ouryt@gmail.com', # Aden's email - admin access
    # Add more emails as needed
  ].freeze
  
  # Check if user has permanent subscription access
  def has_permanent_subscription?
    permanent_subscription? || PERMANENT_SUBSCRIPTION_EMAILS.include?(email.downcase)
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
    !user_has_active_subscription? && !demo_mode?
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
    subscription_status == 'active' && current_period_end&.future?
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
        latest_tracking = youtube_subscription.daily_view_trackings
                                            .where(tracked_date: start_date..end_date)
                                            .order(:tracked_date)
                                            .last
        
        total_views = latest_tracking&.total_views || 0
      end
    end
    
    total_views
  end

  def youtube_connected?
    subscriptions.active.where(platform: 'youtube').exists?
  end

  # Allow name to be updated through Devise
  def self.find_for_database_authentication(warden_conditions)
    conditions = warden_conditions.dup
    if login = conditions.delete(:login)
      where(conditions.to_h).where(["lower(email) = :value", { value: login.downcase }]).first
    elsif conditions.has_key?(:email)
      where(conditions.to_h).first
    end
  end
  
  # Default scope to exclude deleted users
  scope :active, -> { where(deleted_at: nil) }
  
  # Seed demo data for new users when demo mode is enabled
  after_create :seed_demo_data, if: -> { DemoMode.enabled? }

  def demo_mode?
    # Handle case where demo_mode column doesn't exist yet (migration not applied)
    return false unless respond_to?(:demo_mode) && has_attribute?(:demo_mode)
    !!self.demo_mode
  end

  private
  def seed_demo_data
    Rails.logger.info "🌱 Seeding demo data for user ##{id}"
    seed_file = Rails.root.join('db', 'seeds', 'demo_youtube_data.rb')
    load(seed_file) if File.exist?(seed_file)
  rescue => e
    Rails.logger.error "Error seeding demo data: #{e.message}"
  end
end
