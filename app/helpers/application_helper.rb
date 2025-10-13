module ApplicationHelper
  def admin_user?
    user_signed_in? && current_user.email == 'perfect4ouryt@gmail.com'
  end
  
  def posthog_api_key
    Rails.application.credentials.dig(:posthog, :public_key) || ENV['POSTHOG_API_KEY'] || 'YOUR_PUBLIC_POSTHOG_API_KEY'
  end
  
  def posthog_configured?
    key = Rails.application.credentials.dig(:posthog, :public_key) || ENV['POSTHOG_API_KEY']
    key.present? && !key.to_s.include?('placeholder') && !key.to_s.include?('YOUR_PUBLIC_POSTHOG_API_KEY')
  end
  
  def format_large_number(number)
    return '0' if number.nil? || number == 0
    
    case number
    when 0...1_000
      number.to_s
    when 1_000...1_000_000
      "#{(number / 1_000.0).round(1)}K"
    when 1_000_000...1_000_000_000
      "#{(number / 1_000_000.0).round(1)}M"
    else
      "#{(number / 1_000_000_000.0).round(1)}B"
    end
  end
  
  def format_watch_time(hours)
    return '0h' if hours.nil? || hours == 0
    
    case hours
    when 0...1_000
      "#{hours.round(0)}h"
    when 1_000...1_000_000
      "#{(hours / 1_000.0).round(1)}K h"
    when 1_000_000...1_000_000_000
      "#{(hours / 1_000_000.0).round(1)}M h"
    else
      "#{(hours / 1_000_000_000.0).round(1)}B h"
    end
  end
  
  def format_revenue(amount)
    return '$0' if amount.nil? || amount == 0
    
    case amount
    when 0...1_000
      "$#{amount.round(2)}"
    when 1_000...1_000_000
      "$#{(amount / 1_000.0).round(1)}K"
    when 1_000_000...1_000_000_000
      "$#{(amount / 1_000_000.0).round(1)}M"
    else
      "$#{(amount / 1_000_000_000.0).round(1)}B"
    end
  end
  
  def has_advanced_analytics?(subscription)
    return false unless subscription
    
    case subscription.platform
    when 'youtube'
      # Check if YouTube Analytics API is enabled
      subscription.auth_token.present? && subscription.refresh_token.present?
    when 'tiktok'
      # TikTok requires business account
      false
    else
      false
    end
  end
  
  def analytics_placeholder_message(platform)
    case platform&.downcase
    when 'youtube'
      'Enable YouTube Analytics API for advanced analytics'
    when 'tiktok'
      'TikTok advanced analytics require business account'
    when 'instagram'
      'Instagram advanced analytics coming soon'
    when 'facebook'
      'Facebook advanced analytics coming soon'
    when 'twitter'
      'Twitter advanced analytics coming soon'
    else
      'Advanced analytics coming soon'
    end
  end

  # Helper to determine if the current page should have theme control
  # Theme system should only apply to dashboard/authenticated pages
  def dashboard_page?
    # Skip theme on public pages
    return false if controller_name == 'pages' && action_name == 'home'
    return false if controller_name == 'billing' && action_name == 'pricing'
    return false if devise_controller? && !user_signed_in?
    
    # Apply theme to authenticated dashboard areas
    return true if user_signed_in? && (
      controller_name == 'pages' && action_name == 'dashboard' ||
      controller_name == 'settings' ||
      controller_name == 'videos' ||
      controller_name == 'analytics' ||
      controller_name == 'subscriptions' ||
      (controller_name == 'billing' && action_name != 'pricing')
    )
    
    # Default to no theme for safety
    false
  end

  # Helper to determine if the current page is one where the chat UI should be hidden.
  # This is used to avoid showing the chat button on sensitive or irrelevant pages
  # like sign-in, settings, billing, etc.
  def restricted_page_for_chat?
    # List of controllers where the chat interface should always be hidden.
    restricted_controllers = %w[
      sessions registrations passwords confirmations unlocks
      settings billing subscriptions
    ]

    # Hide on all Devise-related controllers and settings/billing pages.
    return true if restricted_controllers.include?(controller_name)

    # Hide on all admin pages
    return true if controller.class.name.start_with?('Admin::')

    # Hide on the marketing home page.
    return true if controller_name == 'pages' && action_name == 'home'

    # Hide on the pricing page.
    return true if current_page?(pricing_path) rescue false

    # Otherwise, show the chat.
    false
  end
end
