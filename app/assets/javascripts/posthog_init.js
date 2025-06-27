// PostHog Production Initialization
// This file provides a clean, separate PostHog setup for production

document.addEventListener("turbo:load", function () {
  // Only initialize in production and if PostHog key is available
  if (typeof window.posthog !== 'undefined' && !window.posthog.__initialized) {
    const posthogKey = document.querySelector('meta[name="posthog-key"]')?.content;
    
    if (posthogKey && posthogKey !== 'POSTHOG_KEY_NOT_SET') {
      posthog.init(posthogKey, {
        api_host: "https://app.posthog.com",
        
        // Production settings
        loaded: function(posthog) {
          console.log('✅ PostHog initialized via separate script');
          window.posthog.__initialized = true;
        },
        
        // Session recording
        session_recording: {
          enabled: true,
          sample_rate: 1.0,
          minimum_duration: 5000
        },
        
        // Privacy settings
        respect_dnt: false,
        opt_out_capturing_by_default: false
      });
    } else {
      console.log('⚠️ PostHog key not configured for production');
    }
  }
}); 