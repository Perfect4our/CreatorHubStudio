import { Controller } from "@hotwired/stimulus"

// Simplified Button Controller focused on specific button functionality
export default class extends Controller {
  static targets = ["dropdown", "timeWindow", "period", "export", "share"]

  connect() {
    console.log("🔘 Button controller connected - Simplified for better performance")
    
    this.initializeDropdowns()
    this.setupSpecificButtonHandling()
  }

  disconnect() {
    // Clean up any pending operations
    this.cancelPendingOperations()
  }

  // Initialize only dropdowns that need custom handling (not navigation)
  initializeDropdowns() {
    // Fix any stuck dropdowns (excluding navbar and navigation)
    this.element.querySelectorAll('.dropdown-toggle').forEach(toggle => {
      // Skip navbar dropdown and navigation links - let them handle themselves
      if (toggle.id === 'navbarDropdown' || 
          toggle.closest('.navbar') || 
          toggle.closest('[data-controller*="navigation"]') ||
          toggle.dataset.navigationTarget) {
        return
      }
      
      // Reset any stuck states for actual dropdowns (time selectors, etc.)
      toggle.removeAttribute('disabled')
      toggle.style.pointerEvents = 'auto'
      toggle.style.cursor = 'pointer'
    })

    // Handle only specific dropdown functionality (time windows, etc.)
    this.element.querySelectorAll('.dropdown').forEach(dropdown => {
      // Skip navbar dropdown and navigation dropdowns
      if (dropdown.closest('.navbar') || 
          dropdown.closest('[data-controller*="navigation"]')) {
        return
      }
      
      const toggle = dropdown.querySelector('.dropdown-toggle')
      const menu = dropdown.querySelector('.dropdown-menu')
      
      // Only handle specific dropdowns like time selectors
      if (toggle && menu && (toggle.id === 'timeWindowDropdown' || toggle.classList.contains('time-selector'))) {
        toggle.addEventListener('click', (e) => {
          e.preventDefault()
          e.stopPropagation()
          this.toggleDropdown(dropdown)
        })
      }
    })

    // Handle dropdown item clicks only for specific dropdowns
    this.element.querySelectorAll('.dropdown-item').forEach(item => {
      // Only handle items in time selector or similar specific dropdowns
      if (item.closest('#timeWindowDropdown') || item.closest('.time-selector')) {
        item.addEventListener('click', (e) => {
          e.preventDefault()
          this.handleDropdownSelection(e)
        })
      }
    })

    // Add click outside to close specific dropdowns only
    document.addEventListener('click', (e) => {
      if (!e.target.closest('.dropdown') || e.target.closest('.navbar')) {
        this.closeSpecificDropdowns()
      }
    })
  }

  // Setup handling only for specific buttons that need loading states
  setupSpecificButtonHandling() {
    // Only handle specific buttons that actually need loading states
    const specificButtons = this.element.querySelectorAll(
      '.export-btn, .share-btn, #refresh-button, [data-action*="button#"], .btn[data-loading]'
    )
    
    specificButtons.forEach(button => {
      button.addEventListener('click', (event) => {
        // Only add loading state to buttons that specifically need it
        if (button.classList.contains('export-btn') || 
            button.classList.contains('share-btn') ||
            button.id === 'refresh-button' ||
            button.dataset.loading) {
          this.setButtonLoading(button, true)
          this.trackPendingOperation(button)
        }
      })
    })
  }

  // Simplified button loading state
  setButtonLoading(button, isLoading) {
    if (isLoading) {
      button.disabled = true
      button.classList.add('loading')
      const originalText = button.innerHTML
      button.dataset.originalText = originalText
      button.innerHTML = `<span class="spinner-border spinner-border-sm me-2"></span>Loading...`
    } else {
      button.disabled = false
      button.classList.remove('loading')
      if (button.dataset.originalText) {
        button.innerHTML = button.dataset.originalText
        delete button.dataset.originalText
      }
    }
  }

  // Toggle only specific dropdowns
  toggleDropdown(dropdown) {
    const toggle = dropdown.querySelector('.dropdown-toggle')
    const menu = dropdown.querySelector('.dropdown-menu')
    const isOpen = menu.classList.contains('show')

    if (isOpen) {
      menu.classList.remove('show')
      toggle.setAttribute('aria-expanded', 'false')
    } else {
      // Close other specific dropdowns first
      this.closeSpecificDropdowns()
      menu.classList.add('show')
      toggle.setAttribute('aria-expanded', 'true')
    }
  }

  // Close only specific dropdowns (not navigation or navbar)
  closeSpecificDropdowns() {
    this.element.querySelectorAll('.dropdown-menu').forEach(menu => {
      if (!menu.closest('.navbar') && 
          !menu.closest('[data-controller*="navigation"]') &&
          (menu.closest('#timeWindowDropdown') || menu.closest('.time-selector'))) {
        menu.classList.remove('show')
      }
    })
    
    this.element.querySelectorAll('.dropdown-toggle').forEach(toggle => {
      if (!toggle.closest('.navbar') && 
          !toggle.closest('[data-controller*="navigation"]') &&
          (toggle.id === 'timeWindowDropdown' || toggle.classList.contains('time-selector'))) {
        toggle.setAttribute('aria-expanded', 'false')
      }
    })
  }

  // Simplified dropdown selection handling
  handleDropdownSelection(event) {
    const item = event.currentTarget
    const dropdown = item.closest('.dropdown')
    
    // Handle time window selection
    if (item.hasAttribute('href') && item.getAttribute('href') !== '#') {
      this.setButtonLoading(item, true)
      this.trackPendingOperation(item)
      window.location.href = item.getAttribute('href')
      return
    }

    // Handle period selection
    if (item.hasAttribute('data-period')) {
      this.handlePeriodSelection(item, dropdown)
      return
    }

    // Handle custom actions
    if (item.id === 'customRangeLink') {
      this.handleCustomRange()
      return
    }

    // Close dropdown after selection
    this.closeSpecificDropdowns()
  }

  // Simplified period selection
  handlePeriodSelection(item, dropdown) {
    const period = item.getAttribute('data-period')
    const toggle = dropdown.querySelector('.dropdown-toggle')
    const textSpan = toggle.querySelector('#selectedPeriodText, #selectedTimeWindowText')
    
    // Update active state
    dropdown.querySelectorAll('.dropdown-item').forEach(i => i.classList.remove('active'))
    item.classList.add('active')
    
    // Update button text
    if (textSpan) {
      textSpan.textContent = item.textContent.trim()
    }
    
    // Handle custom period
    if (period === 'custom') {
      this.handleCustomRange()
    } else {
      // Set loading state for navigation
      this.setButtonLoading(item, true)
      
      // Reload page with new period
      const url = new URL(window.location.href)
      url.searchParams.set('time_window', period)
      this.trackPendingOperation(item)
      window.location.href = url.toString()
    }
    
    this.closeSpecificDropdowns()
  }

  // Simplified custom range handling
  handleCustomRange() {
    // Simple prompt for now - can be enhanced with a date picker later
    const startDate = prompt('Enter start date (YYYY-MM-DD):')
    const endDate = prompt('Enter end date (YYYY-MM-DD):')
    
    if (startDate && endDate) {
      const url = new URL(window.location.href)
      url.searchParams.set('start_date', startDate)
      url.searchParams.set('end_date', endDate)
      url.searchParams.set('time_window', 'custom')
      
      window.location.href = url.toString()
    }
  }

  // Simplified export functionality
  export(event) {
    event.preventDefault()
    
    const button = event.currentTarget
    
    // Prevent double-clicks
    if (button.disabled) {
      return
    }
    
    // Set loading state
    this.setButtonLoading(button, true)
    
    try {
      // Get current page data for export
      const url = new URL(window.location.href)
      url.searchParams.set('format', 'csv')
      
      // Simple download approach
      const link = document.createElement('a')
      link.href = url.toString()
      link.download = `dashboard-export-${new Date().toISOString().split('T')[0]}.csv`
      document.body.appendChild(link)
      link.click()
      document.body.removeChild(link)
      
      this.showNotification('Export started! Download will begin shortly.', 'success')
      
      setTimeout(() => {
        this.setButtonLoading(button, false)
      }, 2000)
    } catch (error) {
      console.error('Export error:', error)
      this.showNotification('Export failed. Please try again.', 'error')
      this.setButtonLoading(button, false)
    }
  }

  // Simplified share functionality
  share(event) {
    event.preventDefault()
    
    const button = event.currentTarget
    
    // Prevent double-clicks
    if (button.disabled) {
      return
    }
    
    // Set loading state
    this.setButtonLoading(button, true)
    
    const url = window.location.href
    
    try {
      if (navigator.share) {
        // Use native share API if available
        navigator.share({
          title: 'CreatorHub Studio Dashboard',
          text: 'Check out my content analytics dashboard',
          url: url
        }).finally(() => {
          this.setButtonLoading(button, false)
        })
      } else {
        // Fallback to clipboard
        navigator.clipboard.writeText(url).then(() => {
          this.showNotification('Dashboard link copied to clipboard!', 'success')
        }).catch(() => {
          this.showNotification('Unable to copy link. Please copy manually: ' + url, 'info')
        }).finally(() => {
          this.setButtonLoading(button, false)
        })
      }
    } catch (error) {
      console.error('Share error:', error)
      this.showNotification('Share failed. Please try again.', 'error')
      this.setButtonLoading(button, false)
    }
  }

  // Enhanced notification with better integration
  showNotification(message, type = 'success') {
    // Try to use global notification controller
    if (window.notificationController) {
      window.notificationController.showNotification(message, type)
      return
    }
    
    // Fallback to Stimulus notification controller
    const notificationElement = document.querySelector('[data-controller*="notification"]')
    if (notificationElement) {
      const controller = this.application.getControllerForElementAndIdentifier(notificationElement, 'notification')
      if (controller) {
        controller.show(message, type)
        return
      }
    }
    
    // Final fallback - enhanced notification
    this.createFallbackNotification(message, type)
  }

  createFallbackNotification(message, type) {
    const getIcon = (type) => {
      const icons = {
        success: 'fa-check',
        error: 'fa-exclamation-triangle',
        warning: 'fa-exclamation-circle',
        info: 'fa-info-circle'
      }
      return icons[type] || icons.info
    }

    const notification = document.createElement('div')
    notification.className = `notification notification-${type}`
    notification.innerHTML = `
      <div class="notification-icon">
        <i class="fas ${getIcon(type)}"></i>
      </div>
      <div class="notification-content">
        <p class="notification-message">${message}</p>
      </div>
      <button type="button" class="notification-close">
        <i class="fas fa-times"></i>
      </button>
      <div class="notification-progress"></div>
    `
    
    // Add to container or create one
    let container = document.querySelector('.notification-container')
    if (!container) {
      container = document.createElement('div')
      container.className = 'notification-container'
      document.body.appendChild(container)
    }
    container.appendChild(notification)
    
    // Setup animations and lifecycle
    notification.style.opacity = '0'
    notification.style.transform = 'translateX(100%) scale(0.9)'
    
    requestAnimationFrame(() => {
      notification.style.transition = 'all 0.4s cubic-bezier(0.34, 1.56, 0.64, 1)'
      notification.style.opacity = '1'
      notification.style.transform = 'translateX(0) scale(1)'
    })

    // Progress bar
    const progressBar = notification.querySelector('.notification-progress')
    if (progressBar) {
      progressBar.style.animation = 'notification-progress 5s linear forwards'
    }
    
    // Auto-remove and add close handler
    const removeNotification = () => {
      notification.style.opacity = '0'
      notification.style.transform = 'translateX(100%) scale(0.9)'
      setTimeout(() => notification.remove(), 300)
    }
    
    notification.querySelector('.notification-close').addEventListener('click', removeNotification)
    setTimeout(removeNotification, 5000)
  }

  // Track pending operations for cleanup
  trackPendingOperation(element) {
    if (!this.pendingOperations) {
      this.pendingOperations = new Set()
    }
    this.pendingOperations.add(element)
    
    // Auto-cleanup after reasonable timeout
    setTimeout(() => {
      this.completePendingOperation(element)
    }, 30000) // 30 second timeout
  }

  completePendingOperation(element) {
    if (this.pendingOperations) {
      this.pendingOperations.delete(element)
    }
    
    this.setButtonLoading(element, false)
  }

  cancelPendingOperations() {
    if (this.pendingOperations) {
      this.pendingOperations.forEach(element => {
        this.completePendingOperation(element)
      })
      this.pendingOperations.clear()
    }
  }

  // Determine if an element will make a request
  elementWillMakeRequest(element) {
    // Check for various indicators that a request will be made
    return !!(
      element.dataset.request ||
      element.dataset.action ||
      element.dataset.url ||
      element.dataset.remote ||
      (element.href && element.href !== '#' && !element.href.startsWith('javascript:')) ||
      element.closest('form') ||
      element.classList.contains('export') ||
      element.classList.contains('share') ||
      element.id === 'refresh-button'
    )
  }
} 