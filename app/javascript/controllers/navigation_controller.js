import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["link"]
  static values = { 
    currentPage: String,
    loadingTimeout: { type: Number, default: 5000 }
  }

  connect() {
    console.log('🧭 Navigation controller connected')
    
    // Initialize page load handlers
    this.initializePageLoadHandlers()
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
  }

  handlePageLoad() {
    console.log('📄 Navigation: Page loaded, updating active states')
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
    
    // Exact path match for simple pages
    if (linkPath === currentPath) {
      // For dashboard, check if it's a platform-specific view
      if (currentPath === '/dashboard') {
        const currentPlatform = currentParams.get('platform')
        const linkPlatform = linkParams.get('platform')
        
        // Special case: "All Platforms" on dashboard should never be highlighted
        const isAllPlatformsLink = link.textContent.trim().includes('All Platforms')
        if (isAllPlatformsLink) {
          return false
        }
        
        // Only highlight platform links when on exact matching platform
        if (linkPlatform) {
          return linkPlatform === currentPlatform
        }
        
        // Highlight "Dashboard" only when no platform is selected
        const isDashboardLink = link.textContent.trim() === 'Dashboard'
        return isDashboardLink && !currentPlatform
      }
      
      return true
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
    // Clear any existing temporary states
    this.clearTemporaryStates()
    
    // Add temporary loading state
    link.style.opacity = '0.7'
    link.classList.add('temp-loading')
    
    // Add loading spinner if we detect slow navigation
    this.loadingTimeout = setTimeout(() => {
      this.showLoadingOverlay()
    }, 150) // Only show if taking longer than 150ms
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
    
    this.hideLoadingOverlay()
  }

  showLoadingOverlay() {
    let overlay = document.getElementById('nav-loading-overlay')
    if (!overlay) {
      overlay = document.createElement('div')
      overlay.id = 'nav-loading-overlay'
      overlay.innerHTML = `
        <div class="loading-content">
          <div class="spinner-border text-primary" role="status">
            <span class="visually-hidden">Loading...</span>
          </div>
          <p class="mt-2 text-muted">Loading page...</p>
        </div>
      `
      document.body.appendChild(overlay)
    }
    overlay.style.display = 'flex'
  }

  hideLoadingOverlay() {
    const overlay = document.getElementById('nav-loading-overlay')
    if (overlay) {
      overlay.style.display = 'none'
    }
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
      
      if (window.posthog) {
        window.posthog.capture('navigation_click', event.properties)
      }
      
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

  // URL parameter helper
  urlParamsMatch(params1, params2) {
    const keys1 = Array.from(params1.keys()).sort()
    const keys2 = Array.from(params2.keys()).sort()
    
    if (keys1.length !== keys2.length) return false
    
    return keys1.every(key => params1.get(key) === params2.get(key))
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