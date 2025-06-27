import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["link", "loadingIndicator"]
  static values = { 
    currentPage: String,
    loadingTimeout: { type: Number, default: 5000 }
  }

  connect() {
    this.setupInstantNavigation()
    this.setupLoadingIndicators()
    this.initializePageState()
    console.log("🚀 Navigation controller connected - instant sidebar navigation enabled")
  }

  disconnect() {
    this.cleanupLoadingStates()
  }

  setupInstantNavigation() {
    // Add instant click handling for all navigation links
    this.element.addEventListener('click', this.handleNavigationClick.bind(this))
  }

  setupLoadingIndicators() {
    // Create a global loading overlay that can be shown during navigation
    if (!document.getElementById('global-loading-overlay')) {
      const loadingOverlay = document.createElement('div')
      loadingOverlay.id = 'global-loading-overlay'
      loadingOverlay.innerHTML = `
        <div class="loading-content">
          <div class="loading-spinner">
            <div class="spinner-border text-primary" role="status">
              <span class="visually-hidden">Loading...</span>
            </div>
          </div>
          <div class="loading-text mt-3">Loading page...</div>
        </div>
      `
      loadingOverlay.style.cssText = `
        position: fixed;
        top: 0;
        left: 0;
        width: 100%;
        height: 100%;
        background: rgba(255, 255, 255, 0.9);
        backdrop-filter: blur(2px);
        z-index: 9999;
        display: none;
        align-items: center;
        justify-content: center;
        transition: opacity 0.2s ease-in-out;
      `
      document.body.appendChild(loadingOverlay)
    }
  }

  initializePageState() {
    // Set active states and initialize any page-specific behavior
    this.updateActiveStates()
  }

  handleNavigationClick(event) {
    const link = event.target.closest('a.nav-link[href]')
    
    // Handle non-navigation clicks (clear active states)
    if (!link || !link.href || link.href === '#' || 
        link.href.includes('javascript:') || 
        link.classList.contains('disabled')) {
      
      // If this is a non-navigation link, just clear temporary active states
      if (link) {
        this.clearTemporaryActiveStates()
      }
      return
    }

    // Check if it's an external link or has special handling
    if (link.target === '_blank' || link.hostname !== window.location.hostname) {
      return
    }

    // Store original URL for change detection
    this.originalUrl = window.location.href

    // Immediate visual feedback
    this.showInstantFeedback(link)
    
    // Set loading state
    this.startLoadingState(link)
    
    // Track navigation (non-blocking)
    this.trackNavigation(link)
    
    // Let the browser handle the actual navigation
    // Don't prevent default - we want instant navigation
  }

  clearTemporaryActiveStates() {
    // Remove any temporarily added active states and restore proper states
    setTimeout(() => {
      this.updateActiveStates()
    }, 10)
  }

  showInstantFeedback(link) {
    // Only provide feedback for actual navigation links
    if (link.href === '#' || link.href.includes('javascript:') || link.classList.contains('disabled')) {
      return // Don't show feedback for non-navigation links
    }
    
    // Remove active class from all links
    this.element.querySelectorAll('.nav-link').forEach(navLink => {
      navLink.classList.remove('active')
    })
    
    // Add active class to clicked link immediately only if it will actually navigate
    const linkUrl = new URL(link.href, window.location.origin)
    if (linkUrl.pathname !== window.location.pathname || 
        linkUrl.search !== window.location.search) {
      link.classList.add('active')
    }
    
    // Add visual loading state to the link
    const originalContent = link.innerHTML
    link.dataset.originalContent = originalContent
    
    // Add loading spinner to the link
    const icon = link.querySelector('i')
    if (icon) {
      icon.className = 'fas fa-spinner fa-spin'
    }
    
    // Reduce opacity slightly to show it's loading
    link.style.opacity = '0.8'
  }

  startLoadingState(link) {
    const destination = this.getPageIdentifier(link.href)
    
    // Show loading overlay after a small delay if page hasn't loaded yet
    setTimeout(() => {
      if (!this.hasPageChanged()) {
        this.showLoadingOverlay(destination)
      }
    }, 150)

    // Set a maximum loading time
    setTimeout(() => {
      this.hideLoadingOverlay()
      this.restoreOriginalState()
    }, this.loadingTimeoutValue)

    // Listen for page load completion
    this.setupPageLoadListener()
  }

  showLoadingOverlay(destination) {
    const overlay = document.getElementById('global-loading-overlay')
    if (overlay) {
      const loadingText = overlay.querySelector('.loading-text')
      if (loadingText) {
        loadingText.textContent = `Loading ${destination}...`
      }
      overlay.style.display = 'flex'
      // Fade in
      setTimeout(() => {
        overlay.style.opacity = '1'
      }, 10)
    }
  }

  hideLoadingOverlay() {
    const overlay = document.getElementById('global-loading-overlay')
    if (overlay) {
      overlay.style.opacity = '0'
      setTimeout(() => {
        overlay.style.display = 'none'
      }, 200)
    }
  }

  setupPageLoadListener() {
    // Listen for various page load events
    const handlePageLoad = () => {
      this.hideLoadingOverlay()
      this.restoreOriginalState()
      // Small delay to ensure DOM is fully updated
      setTimeout(() => {
        this.updateActiveStates()
      }, 50)
    }

    // Multiple event listeners to catch different loading scenarios
    document.addEventListener('DOMContentLoaded', handlePageLoad, { once: true })
    window.addEventListener('load', handlePageLoad, { once: true })
    
    // For Turbo/AJAX navigation
    if (window.Turbo) {
      document.addEventListener('turbo:load', handlePageLoad, { once: true })
    }
    
    // Listen for popstate (back/forward button)
    window.addEventListener('popstate', handlePageLoad, { once: true })
    
    // Fallback: detect URL change
    const checkUrlChange = () => {
      if (this.hasPageChanged()) {
        handlePageLoad()
      } else {
        setTimeout(checkUrlChange, 100)
      }
    }
    setTimeout(checkUrlChange, 100)
  }

  hasPageChanged() {
    return window.location.href !== this.originalUrl
  }

  getPageIdentifier(url) {
    try {
      const pathname = new URL(url).pathname
      const segments = pathname.split('/').filter(Boolean)
      
      if (segments.length === 0) return 'Dashboard'
      if (segments[0] === 'dashboard') return 'Dashboard'
      if (segments[0] === 'subscriptions') return 'Linked Accounts'
      if (segments[0] === 'videos') return 'Videos'
      if (segments[0] === 'analytics') return 'Analytics'
      if (segments[0] === 'settings') return 'Settings'
      if (segments[0] === 'billing') return 'Billing'
      
      return segments[0].charAt(0).toUpperCase() + segments[0].slice(1)
    } catch (e) {
      return 'Page'
    }
  }

  trackNavigation(link) {
    // Non-blocking analytics tracking
    setTimeout(() => {
      try {
        if (window.posthog) {
          posthog.capture('instant_navigation_clicked', {
            destination: link.href,
            link_text: link.textContent.trim(),
            platform: link.dataset.platform,
            from_page: window.location.pathname,
            timestamp: new Date().toISOString()
          })
        }
        console.log('📊 Navigation tracked:', link.href)
      } catch (e) {
        console.log('Analytics tracking error (non-blocking):', e)
      }
    }, 0)
  }

  updateActiveStates() {
    // Update active states based on current URL
    const currentUrl = window.location.href
    const currentPath = window.location.pathname
    const currentParams = new URLSearchParams(window.location.search)
    
    this.element.querySelectorAll('.nav-link').forEach(link => {
      link.classList.remove('active')
      
      // Skip disabled links and non-navigation links
      if (link.classList.contains('disabled') || 
          link.href === '#' || 
          link.href.includes('javascript:')) {
        return
      }
      
      const linkUrl = new URL(link.href, window.location.origin)
      const linkPath = linkUrl.pathname
      const linkParams = new URLSearchParams(linkUrl.search)
      
      // Check if this link should be active
      if (this.isLinkActive(linkPath, linkParams, currentPath, currentParams, link)) {
        link.classList.add('active')
      }
    })
  }

  isLinkActive(linkPath, linkParams, currentPath, currentParams, linkElement) {
    // Exact URL match (including parameters)
    if (linkElement.href === window.location.href) {
      return true
    }
    
    // Determine if this is a platform link or main navigation link
    const isPlatformLink = linkParams.has('platform') || 
                          linkElement.dataset.platform || 
                          linkElement.textContent.trim().includes('All Platforms') ||
                          (linkElement.closest('li') && this.isUnderPlatformsHeading(linkElement))
    
    if (isPlatformLink) {
      return this.isPlatformLinkActive(linkPath, linkParams, currentPath, currentParams, linkElement)
    } else {
      return this.isMainNavActive(linkPath, currentPath, linkParams, currentParams)
    }
  }

  isMainNavActive(linkPath, currentPath, linkParams, currentParams) {
    // Exact path and parameter match for main navigation
    const pathMatches = linkPath === currentPath
    const paramsMatch = this.urlParamsMatch(linkParams, currentParams)
    
    // Dashboard - active when on dashboard and no platform parameters
    if (linkPath === '/dashboard' && (currentPath === '/' || currentPath === '/dashboard')) {
      // Dashboard is active when:
      // 1. Link has no platform params AND current page has no platform params
      // 2. OR both have matching params (including time_window)
      return (!linkParams.has('platform') && !currentParams.has('platform')) || paramsMatch
    }
    
    // Revenue - exact path match
    if (linkPath === '/revenue' && currentPath === '/revenue') {
      return true
    }
    
    // Other main sections - exact path match only (no platform considerations)
    if (linkPath === '/subscriptions' && currentPath === '/subscriptions') {
      return !linkParams.has('platform') && !currentParams.has('platform')
    }
    
    if (linkPath === '/settings' && currentPath === '/settings') {
      return !linkParams.has('platform') && !currentParams.has('platform')
    }
    
    // Videos section - must be exact match
    if (linkPath === '/videos' && currentPath === '/videos') {
      return !linkParams.has('platform') && !currentParams.has('platform')
    }
    
    // Analytics section - must be exact match
    if (linkPath.startsWith('/analytics') && currentPath.startsWith('/analytics')) {
      return !linkParams.has('platform') && !currentParams.has('platform')
    }
    
    return false
  }

  isPlatformLinkActive(linkPath, linkParams, currentPath, currentParams, linkElement) {
    // Only check platform links if we're on a page that supports platforms
    if (!currentPath.match(/^\/(dashboard|videos|analytics)/)) {
      return false
    }
    
    // Must be on the same base path
    if (linkPath !== currentPath) {
      return false
    }
    
    // Get platform from link
    const linkPlatform = linkParams.get('platform') || linkElement.dataset.platform
    const currentPlatform = currentParams.get('platform')
    
    // Special case: "All Platforms" on dashboard should NEVER be active
    // because it redirects to plain dashboard (which should highlight "Dashboard" instead)
    if (currentPath === '/dashboard' && 
        (linkPlatform === 'all' || linkElement.textContent.trim().includes('All Platforms'))) {
      return false
    }
    
    // For "All Platforms" links on other pages (videos, analytics)
    if (linkPlatform === 'all' || (!linkPlatform && linkElement.textContent.includes('All Platforms'))) {
      // Active if no platform specified or platform is 'all'
      return !currentPlatform || currentPlatform === 'all'
    }
    
    // For specific platform links
    if (linkPlatform) {
      return linkPlatform === currentPlatform
    }
    
    return false
  }

  urlParamsMatch(linkParams, currentParams) {
    // Helper method to compare URL parameters
    const linkParamEntries = Array.from(linkParams.entries())
    const currentParamEntries = Array.from(currentParams.entries())
    
    // If different number of parameters, they don't match
    if (linkParamEntries.length !== currentParamEntries.length) {
      return false
    }
    
    // Check each parameter
    for (const [key, value] of linkParamEntries) {
      if (currentParams.get(key) !== value) {
        return false
      }
    }
    
    return true
  }

  isUnderPlatformsHeading(linkElement) {
    // Check if this link appears after the "Platforms" heading in the sidebar
    let currentElement = linkElement.closest('li')
    
    // Look backwards for the platforms heading
    while (currentElement) {
      currentElement = currentElement.previousElementSibling
      
      if (currentElement && currentElement.querySelector('.sidebar-heading')) {
        const headingText = currentElement.querySelector('.sidebar-heading').textContent.trim()
        if (headingText.includes('Platforms')) {
          return true
        }
        // If we hit another heading, stop looking
        break
      }
    }
    
    return false
  }

  restoreOriginalState() {
    // Restore original content and states for all links
    this.element.querySelectorAll('.nav-link').forEach(link => {
      if (link.dataset.originalContent) {
        link.innerHTML = link.dataset.originalContent
        delete link.dataset.originalContent
      }
      link.style.opacity = ''
    })
  }

  cleanupLoadingStates() {
    this.hideLoadingOverlay()
    this.restoreOriginalState()
  }

  // Public method for external use
  navigateToPage(url, options = {}) {
    this.originalUrl = window.location.href
    
    if (options.showLoading !== false) {
      this.showLoadingOverlay(this.getPageIdentifier(url))
    }
    
    if (options.trackNavigation !== false) {
      this.trackNavigation({ href: url, textContent: options.linkText || 'External Navigation' })
    }
    
    window.location.href = url
  }
} 