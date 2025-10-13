Rails.application.routes.draw do
  get "settings/index"
  get "settings/update"
  devise_for :users, controllers: {
    registrations: "users/registrations"
  }
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest

  # ActionCable
  mount ActionCable.server => "/cable"

  # Root path
  root "pages#home"

  # OAuth v2 YouTube flow (distinct routes to avoid legacy collisions)
  get "/auth/youtube/v2",          to: "oauth/youtube#start",    as: :auth_youtube_v2
  get "/auth/youtube/v2/callback", to: "oauth/youtube#callback", as: :auth_youtube_v2_callback

  # Dashboard: New controller with presenter pattern for fast render + realtime updates
  # This route takes precedence over any legacy pages#dashboard
  get "/dashboard", to: "dashboard#show", as: :dashboard

  # Revenue route
  get "/revenue", to: "pages#revenue", as: :revenue

  # AJAX endpoints for dashboard performance optimization
  get "/dashboard/load_analytics_data", to: "pages#load_analytics_data"
  get "/dashboard/load_yearly_history", to: "pages#load_yearly_history"
  get "/dashboard/job_status", to: "pages#job_status", as: :dashboard_job_status
  get "/demo/live_data", to: "pages#demo_live_data", as: :demo_live_data

  # Billing and Subscription Routes
  get "/pricing", to: "billing#pricing", as: :pricing
  get "/billing", to: "billing#index"
  get "/billing/pricing", to: "billing#pricing", as: :billing_pricing
  post "/billing/create_checkout_session", to: "billing#create_checkout_session", as: :create_checkout_session
  get "/billing/success", to: "billing#success", as: :billing_success
  get "/billing/cancel", to: "billing#cancel", as: :billing_cancel
  post "/billing/portal", to: "billing#portal", as: :billing_portal
  delete "/billing/cancel_subscription", to: "billing#cancel_subscription", as: :cancel_subscription
  post "/billing/dev_bypass", to: "billing#dev_bypass"
  post "/billing/activate_free_plan", to: "billing#activate_free_plan", as: :activate_free_plan

  # Subscription status acknowledgment
  post "/acknowledge_subscription_status", to: "pages#acknowledge_subscription_status"

  # Stripe webhooks
  post "/webhooks/stripe", to: "stripe_webhooks#create"

  # AI Chat System Routes
  post "/chat", to: "chat#create", as: :chat
  get "/chat/profiles", to: "chat#profiles", as: :chat_profiles
  post "/chat/predict_video", to: "chat#predict_video", as: :predict_video
  post "/chat/compare_videos", to: "chat#compare_videos", as: :compare_videos
  get "/chat/coaching_notifications", to: "chat#get_coaching_notifications", as: :coaching_notifications
  post "/chat/analytics", to: "chat#analytics", as: :chat_analytics
  post "/chat/trending", to: "chat#trending", as: :chat_trending
  get "/api/user_videos", to: "chat#user_videos", as: :user_videos
  get "/api/usage_stats", to: "chat#usage_stats", as: :usage_stats
  post "/chat/refresh_analytics", to: "chat#refresh_analytics", as: :refresh_analytics
  post "/chat/analyze_image", to: "chat#analyze_image", as: :analyze_image

  # Feedback Routes
  post "/feedback", to: "feedback#create", as: :feedback

  # Admin Feedback Management
  namespace :admin do
    resources :feedback, only: [ :index, :show ] do
      member do
        patch :update_status
        patch :mark_complete
        delete :delete_feedback
      end
    end
  end

  # CSP violation reporting for production security monitoring
  post "/csp-violation-report-endpoint", to: "application#csp_report"

  # Dark mode styles partial route
  get "/shared/dark_mode_styles", to: "application#dark_mode_styles"

  # OAuth callbacks (handle provider response)
  get "/auth/tiktok/callback", to: "subscriptions#tiktok_callback", as: :auth_tiktok_callback
  get "/auth/youtube/callback", to: "subscriptions#youtube_callback", as: :auth_youtube_callback

  # Generic OAuth callback that determines platform
  get "/auth/:platform/callback", to: "subscriptions#create"

  # Subscription resources
  resources :subscriptions, only: [ :index, :new, :create, :destroy ] do
    collection do
      get :simple, action: :simple_index
    end
  end

  # Videos resources
  resources :videos, only: [ :index, :show ] do
    collection do
      post :refresh
    end
  end

  # Analytics routes
  get "/analytics/demographics", to: "analytics#demographics", as: :analytics_demographics
  get "/analytics/comparison", to: "analytics#comparison"
  post "/analytics/track", to: "analytics#track_event"
  post "/analytics/manage_recordings", to: "analytics#manage_recordings"

  # TikTok Analytics API routes
  get "/analytics/tiktok_live_stats", to: "analytics#tiktok_live_stats"
  get "/analytics/tiktok_chart_data", to: "analytics#tiktok_chart_data"
  get "/analytics/tiktok_analytics", to: "analytics#tiktok_analytics"

  # Settings routes
  get "/settings", to: "settings#index"
  patch "/settings/update_realtime", to: "settings#update_realtime"

  # API endpoints for AJAX updates
  namespace :api do
    # HTTP polling endpoints (replacement for ActionCable)
    get "realtime/charts", to: "realtime#charts"
    get "realtime/kpis", to: "realtime#kpis"
    get "realtime/videos", to: "realtime#videos"
    get "realtime/data_status", to: "realtime#data_status"
    get "realtime/job_status", to: "realtime#job_status"

    namespace :v1 do
      resources :analytics, only: [ :index ] do
        collection do
          get :kpi_summary
          get "export.csv", to: "analytics#export_csv"
          get "export.pdf", to: "analytics#export_pdf"
          post :refresh
        end
      end
      resources :videos, only: [ :index, :show ]

      resources :strategy_profiles, only: [ :index, :create, :show, :update, :destroy ]

      # Sync sessions for post-OAuth state tracking
      resources :sync_sessions, only: [ :create, :show ]

      # YouTube daily metrics endpoints
      get "youtube_daily_metrics", to: "youtube_daily_metrics#index"
      post "youtube_daily_metrics/refresh", to: "youtube_daily_metrics#refresh"
      get "youtube_daily_metrics/refresh_status", to: "youtube_daily_metrics#refresh_status"

      # Platform insights endpoints
      get "platform_insights", to: "platform_insights#index"

      # Dashboard endpoints
      post "dashboard/update_period", to: "dashboard#update_period"
      get "dashboard/kpi_summary", to: "dashboard#kpi_summary"
      get "dashboard/top_videos", to: "dashboard#top_videos"
      get "dashboard/platform_insights", to: "dashboard#platform_insights"
      get "dashboard/live_subscribers", to: "dashboard#live_subscribers"
      post "dashboard/update_subscriber_count", to: "dashboard#update_subscriber_count"

      # Real-time polling endpoints (replacing ActionCable)
      get "realtime/charts", to: "realtime#charts"
      get "realtime/kpis", to: "realtime#kpis"
      get "realtime/videos", to: "realtime#videos"
      get "realtime/data_status", to: "realtime#data_status"
      get "realtime/job_status", to: "realtime#job_status"
      post "dashboard/trigger_refresh", to: "dashboard#trigger_refresh"

      # Share links for dashboard
      resources :share_links, only: [ :show, :create, :destroy ] do
        member do
          get :dashboard
        end
      end
    end
  end

  # Chrome devtools well-known endpoint (to prevent console errors)
  get "/.well-known/appspecific/com.chrome.devtools.json", to: proc { [ 204, {}, [ "" ] ] }

  # Admin routes
  namespace :admin do
    resources :analytics, only: [ :index ] do
      collection do
        delete "cancel_subscription/:user_id", to: "analytics#cancel_subscription", as: "cancel_subscription"
      end
    end
  end

  # Sidekiq web UI (protected by admin authentication)
  require "sidekiq/web"
  require "sidekiq-scheduler/web"
  authenticate :user, lambda { |u| u.admin? } do
    mount Sidekiq::Web => "/sidekiq"
  end

  # Pages
  get "privacy", to: "pages#privacy"
  get "terms", to: "pages#terms"
  get "posthog_test", to: "pages#posthog_test"
  get "button_test", to: "pages#button_test"

  if Rails.env.development?
    namespace :admin do
      get "fetch_youtube_data", to: "youtube_data#fetch"
    end

    # Debug routes for development
    get "/__debug/dashboard_status", to: "pages#debug_dashboard_status"
    get "/__debug/stimulus_order", to: "pages#debug_stimulus_order"
  end
end
