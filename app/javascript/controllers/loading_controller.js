import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["indicator", "button"]
  static values = { 
    showOverlay: Boolean,
    timeout: Number 
  }

  connect() {
    this.loadingStates = new Map()
    this.overlayVisible = false
    this.setupEventListeners()
    console.log("⏳ Loading controller connected")
  }

  disconnect() {
    this.cleanupEventListeners()
    this.hideGlobalOverlay()
  }

  setupEventListeners() {
    // Bind handlers to maintain context
    this.handleTurboLoad = this.handleTurboLoad.bind(this)
    this.handlePageLoad = this.handlePageLoad.bind(this)
    
    // Use turbo:load for production compatibility
    document.addEventListener('turbo:load', this.handleTurboLoad)
    
    // Fallback page load listener
    if (document.readyState === 'loading') {
      window.addEventListener('load', this.handlePageLoad)
    }
  }

  cleanupEventListeners() {
    if (this.handleTurboLoad) {
      document.removeEventListener('turbo:load', this.handleTurboLoad)
    }
    if (this.handlePageLoad) {
      window.removeEventListener('load', this.handlePageLoad)
    }
  }

  handleTurboLoad() {
    // Reset loading states on page load
    this.hideAllLoadingStates()
    this.hideGlobalOverlay()
  }

  handlePageLoad() {
    // Handle traditional page loads
    this.hideAllLoadingStates()
    this.hideGlobalOverlay()
  }

  showLoading(event) {
    const element = event.currentTarget
    const elementId = this.getElementId(element)
    
    // Store original content
    this.loadingStates.set(elementId, {
      originalContent: element.innerHTML,
      originalDisabled: element.disabled
    })
    
    // Apply loading state
    this.applyLoadingState(element)
    
    // Show global overlay if configured
    if (this.showOverlayValue) {
      this.showGlobalOverlay()
    }
    
    console.log("⏳ Loading state applied to:", elementId)
  }

  hideLoading(event) {
    const element = event.currentTarget
    this.restoreOriginalState(element)
    this.hideGlobalOverlay()
  }

  applyLoadingState(element) {
    // Disable the element
    element.disabled = true
    
    // Add loading class
    element.classList.add('loading')
    
    // Update content with spinner
    const originalText = element.textContent.trim()
    element.innerHTML = `
      <span class="spinner-border spinner-border-sm me-2" role="status" aria-hidden="true"></span>
      Loading...
    `
  }

  restoreOriginalState(element) {
    const elementId = this.getElementId(element)
    const state = this.loadingStates.get(elementId)
    
    if (state) {
      element.innerHTML = state.originalContent
      element.disabled = state.originalDisabled
      element.classList.remove('loading')
      this.loadingStates.delete(elementId)
    }
  }

  hideAllLoadingStates() {
    // Restore all elements that are in loading state
    this.loadingStates.forEach((state, elementId) => {
      const element = document.getElementById(elementId) || 
                     document.querySelector(`[data-loading-id="${elementId}"]`)
      if (element) {
        this.restoreOriginalState(element)
      }
    })
    this.loadingStates.clear()
  }

  showGlobalOverlay() {
    if (this.overlayVisible) return
    
    let overlay = document.getElementById('global-loading-overlay')
    if (!overlay) {
      overlay = this.createLoadingOverlay()
      document.body.appendChild(overlay)
    }
    
    overlay.style.display = 'flex'
    this.overlayVisible = true
    
    // Auto-hide after timeout if specified
    if (this.timeoutValue) {
      setTimeout(() => {
        this.hideGlobalOverlay()
      }, this.timeoutValue)
    }
  }

  hideGlobalOverlay() {
    const overlay = document.getElementById('global-loading-overlay')
    if (overlay) {
      overlay.style.display = 'none'
    }
    this.overlayVisible = false
  }

  createLoadingOverlay() {
    const overlay = document.createElement('div')
    overlay.id = 'global-loading-overlay'
    overlay.innerHTML = `
      <div class="loading-content">
        <div class="spinner-border text-primary" role="status">
          <span class="visually-hidden">Loading...</span>
        </div>
        <p class="mt-3 mb-0">Please wait...</p>
      </div>
    `
    overlay.style.cssText = `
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
      transition: opacity 0.3s ease;
    `
    
    // Add dark theme support
    overlay.querySelector('.loading-content').style.cssText = `
      background: white;
      padding: 2rem;
      border-radius: 1rem;
      text-align: center;
      box-shadow: 0 4px 6px rgba(0, 0, 0, 0.1);
    `
    
    return overlay
  }

  getElementId(element) {
    if (element.id) return element.id
    
    // Generate a unique ID for the element
    const uniqueId = `loading-${Date.now()}-${Math.random().toString(36).substr(2, 9)}`
    element.setAttribute('data-loading-id', uniqueId)
    return uniqueId
  }

  // Public methods for external use
  static showButtonLoading(buttonSelector) {
    const button = document.querySelector(buttonSelector)
    if (button) {
      const controller = this.controllerForElement(button)
      if (controller) {
        controller.showLoading({ currentTarget: button })
      }
    }
  }

  static hideButtonLoading(buttonSelector) {
    const button = document.querySelector(buttonSelector)
    if (button) {
      const controller = this.controllerForElement(button)
      if (controller) {
        controller.hideLoading({ currentTarget: button })
      }
    }
  }

  static controllerForElement(element) {
    return this.application?.getControllerForElementAndIdentifier(element, 'loading')
  }
}

// Global loading utility functions for production
// Use turbo:load instead of DOMContentLoaded
document.addEventListener('turbo:load', function() {
  // Initialize any existing loading states
  const loadingElements = document.querySelectorAll('.loading')
  loadingElements.forEach(element => {
    // Clear any stuck loading states
    element.classList.remove('loading')
    element.disabled = false
  })
  
  // Hide any existing overlays
  const overlay = document.getElementById('global-loading-overlay')
  if (overlay) {
    overlay.style.display = 'none'
  }
})

// Export utility functions for global use
window.TiktokStudioLoading = {
  show: (selector) => LoadingController.showButtonLoading(selector),
  hide: (selector) => LoadingController.hideButtonLoading(selector)
} 