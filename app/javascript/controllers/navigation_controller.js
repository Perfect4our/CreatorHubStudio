import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["link"]
  static values = { 
    currentPage: String,
    loadingTimeout: { type: Number, default: 5000 }
  }

  connect() {
    console.log('🧭 Navigation controller connected')
    
    // Immediately clear any stuck loading overlays
    this.clearAnyStuckOverlays()
    
    // Bind handlers to maintain context
    this.boundHandleLinkClick = this.handleLinkClick.bind(this)
    
    // Initialize page load handlers
    this.initializePageLoadHandlers()
    
    // Add click handlers for instant feedback
    this.setupClickHandlers()
  }

  disconnect() {
    // Clean up any event listeners
    this.cleanupEventListeners()
  }

  initializePageLoadHandlers() {
    // Bind the function to maintain context
    this.handlePageLoad = this.handlePageLoad.bind(this)
    
    // Listen for both turbo:load (primary) and DOMContentLoaded (fallback)
    document.addEventListener('turbo:load', this.handlePageLoad, { once: true })
    
    // Remove DOMContentLoaded as it's not needed with Turbo
    // document.addEventListener('DOMContentLoaded', this.handlePageLoad, { once: true })
    
    // Also handle direct URL changes
    this.handlePageLoad()
  }

  cleanupEventListeners() {
    if (this.handlePageLoad) {
      document.removeEventListener('turbo:load', this.handlePageLoad)
    }
    
    // Clean up click handlers
    if (this.linkTargets && this.boundHandleLinkClick) {
      this.linkTargets.forEach(link => {
        link.removeEventListener('click', this.boundHandleLinkClick)
      })
    }
  }

  handlePageLoad() {
    console.log('📄 Navigation: Page loaded, updating active states')
    
    // Clear any stuck loading states immediately
    this.clearTemporaryStates()
    
    // Update active states
    this.updateActiveStates()
  }

  updateActiveStates() {
    const currentPath = window.location.pathname
    const currentParams = new URLSearchParams(window.location.search)
    
    // Clear all active states first
    this.linkTargets.forEach(link => {
      link.classList.remove('active')
    })
    
    // Find matching links and set active state
    this.linkTargets.forEach(link => {
      if (this.shouldBeActive(link, currentPath, currentParams)) {
        link.classList.add('active')
        console.log('✅ Navigation: Set active state for', link.textContent.trim())
      }
    })
  }

  shouldBeActive(link, currentPath, currentParams) {
    const linkPath = new URL(link.href).pathname
    const linkParams = new URLSearchParams(new URL(link.href).search)
    
    // Get link text to determine what type of link this is
    const linkText = link.textContent.trim()
    const currentPlatform = currentParams.get('platform')
    const linkPlatform = linkParams.get('platform')
    
    // Main navigation links (Dashboard, Videos, Analytics, etc.)
    const isMainNavLink = ['Dashboard', 'Videos', 'Analytics', 'Settings', 'Revenue', 'Linked Accounts'].includes(linkText)
    
    // Platform links in sidebar (YouTube, TikTok, All Platforms)
    const isPlatformLink = ['YouTube', 'TikTok', 'All Platforms'].includes(linkText) || linkPlatform
    
    // Handle main navigation links
    if (isMainNavLink) {
      // Must be on the same base path
      if (linkPath !== currentPath) {
        return false
      }
      
      // For pages that support platforms (Dashboard, Videos, Analytics)
      if (['/dashboard', '/videos', '/analytics'].includes(currentPath)) {
        // Main nav should be active when no platform is selected OR when link has no platform
        return !linkPlatform && !currentPlatform
      }
      
      // For other pages, just match the path
      return true
    }
    
    // Handle platform links
    if (isPlatformLink) {
      // Platform links only work on platform-supported pages
      if (!['/dashboard', '/videos', '/analytics'].includes(currentPath)) {
        return false
      }
      
      // Must be on the same base path
      if (linkPath !== currentPath) {
        return false
      }
      
      // Special case: "All Platforms" should never be highlighted
      // (it redirects to the main page without platform params)
      if (linkText.includes('All Platforms')) {
        return false
      }
      
      // Platform-specific links (YouTube, TikTok)
      if (linkPlatform) {
        return linkPlatform === currentPlatform
      }
      
      // If it's a platform link but no platform in URL, check by text
      if (linkText === 'YouTube') {
        return currentPlatform === 'youtube'
      }
      if (linkText === 'TikTok') {
        return currentPlatform === 'tiktok'
      }
    }
    
    return false
  }

  // Handle navigation clicks for instant feedback
  handleLinkClick(event) {
    const link = event.currentTarget
    
    // Skip if it's a JavaScript-only link (like disabled revenue)
    if (link.href === '#' || link.href.includes('javascript:')) {
      this.clearTemporaryStates()
      return
    }
    
    // Skip if it's the "All Platforms" button on dashboard
    const isAllPlatformsButton = link.textContent.trim().includes('All Platforms') && 
                                 window.location.pathname === '/dashboard'
    if (isAllPlatformsButton) {
      return
    }
    
    console.log('🚀 Navigation: Instant feedback for', link.textContent.trim())
    
    // Immediate visual feedback
    this.showInstantFeedback(link)
    
    // Non-blocking analytics
    setTimeout(() => {
      this.trackNavigation(link)
    }, 0)
  }

  showInstantFeedback(link) {
    // Clear any existing temporary states first
    this.clearTemporaryStates()
    
    // Add temporary loading state to the specific link only
    link.style.opacity = '0.7'
    link.classList.add('temp-loading')
    
    // DON'T show global loading overlay for navigation - it's too intrusive
    // Just use the link-specific feedback
  }

  clearTemporaryStates() {
    // Clear any loading timeouts
    if (this.loadingTimeout) {
      clearTimeout(this.loadingTimeout)
      this.loadingTimeout = null
    }
    
    // Remove temporary states from all links
    this.linkTargets.forEach(link => {
      link.style.opacity = ''
      link.classList.remove('temp-loading')
    })
    
    // Always hide any loading overlays
    this.hideLoadingOverlay()
  }

  hideLoadingOverlay() {
    // Remove any existing loading overlays
    const overlays = document.querySelectorAll('#nav-loading-overlay, #global-loading-overlay')
    overlays.forEach(overlay => {
      overlay.style.display = 'none'
      // Remove from DOM to prevent accumulation
      overlay.remove()
    })
  }

  trackNavigation(link) {
    try {
      // Non-blocking analytics tracking
      const event = {
        event: 'navigation_click',
        properties: {
          link_text: link.textContent.trim(),
          link_url: link.href,
          source_page: window.location.pathname
        }
      }
      
      // Track navigation event
      this.trackNavigationEvent('navigation_click', event.properties)
      
      // Also send to our analytics endpoint
      fetch('/analytics/track', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content
        },
        body: JSON.stringify(event)
      }).catch(err => {
        console.log('📊 Navigation tracking failed (non-critical):', err.message)
      })
    } catch (error) {
      console.log('📊 Navigation tracking error (non-critical):', error.message)
    }
  }

  // Navigation analytics tracking method - renamed to avoid recursion
  trackNavigationEvent(event, properties = {}) {
    try {
      // Use the global safe capture function if available
      if (window.safePosthogCapture && typeof window.safePosthogCapture === 'function') {
        window.safePosthogCapture(event, properties);
      } else {
        // Fallback to local analytics only
        console.warn('Global safe PostHog capture not available, using fallback');
        fetch('/analytics/track', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content
          },
          body: JSON.stringify({
            event: event,
            properties: properties || {}
          })
        }).catch(error => {
          console.warn('Navigation analytics tracking failed:', error);
        });
      }
    } catch (error) {
      console.error('Error in trackNavigationEvent:', error);
      // Silent fail - don't break navigation
    }
  }

  // URL parameter helper
  urlParamsMatch(params1, params2) {
    const keys1 = Array.from(params1.keys()).sort()
    const keys2 = Array.from(params2.keys()).sort()
    
    if (keys1.length !== keys2.length) return false
    
    return keys1.every(key => params1.get(key) === params2.get(key))
  }

  setupClickHandlers() {
    // Add click handlers to all navigation links
    this.linkTargets.forEach(link => {
      link.addEventListener('click', this.boundHandleLinkClick)
    })
  }

  clearAnyStuckOverlays() {
    // Remove any stuck loading overlays immediately
    const stuckOverlays = document.querySelectorAll('#nav-loading-overlay, #global-loading-overlay, [id*="loading-overlay"]')
    stuckOverlays.forEach(overlay => {
      overlay.style.display = 'none'
      overlay.remove()
    })
    
    // Clear any stuck loading states on links
    document.querySelectorAll('.temp-loading').forEach(element => {
      element.classList.remove('temp-loading')
      element.style.opacity = ''
    })
  }
}

// Global CSS for loading overlay
if (!document.getElementById('nav-loading-styles')) {
  const styles = document.createElement('style')
  styles.id = 'nav-loading-styles'
  styles.textContent = `
    #nav-loading-overlay {
      position: fixed;
      top: 0;
      left: 0;
      width: 100%;
      height: 100%;
      background: rgba(0, 0, 0, 0.5);
      backdrop-filter: blur(2px);
      display: none;
      justify-content: center;
      align-items: center;
      z-index: 9999;
    }
    
    .loading-content {
      background: white;
      padding: 2rem;
      border-radius: 1rem;
      text-align: center;
      box-shadow: 0 4px 6px rgba(0, 0, 0, 0.1);
    }
    
    @media (prefers-color-scheme: dark) {
      .loading-content {
        background: #2c3e50;
        color: white;
      }
    }
    
    .temp-loading {
      transition: opacity 0.2s ease;
    }
  `
  document.head.appendChild(styles)
} 