import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { userId: String }

  connect() {
    try {
      console.log('📊 === DASHBOARD CONTROLLER CONNECT START ===')
      console.log('📊 Dashboard controller connected successfully!')
      console.log('📊 DOM ready state:', document.readyState)
      console.log('📊 Current URL:', window.location.href)
      console.log('📊 User agent:', navigator.userAgent.substring(0, 100))
      console.log('📊 Controller element:', this.element)
      console.log('📊 Has userId value:', this.hasUserIdValue)
      
      // Make controller available globally for debugging
      window.dashboardController = this
    
      this.syncConnectionStatus()
    
    
      const mainStatus = document.getElementById('connection-status-indicator')
      if (mainStatus) {
        const observer = new MutationObserver(() => this.syncConnectionStatus())
        observer.observe(mainStatus, { 
          attributes: true, 
          attributeFilter: ['class'] 
        })
      }
    } catch (error) {
      console.error('📊 ❌ Dashboard controller error:', error)
      console.error('📊 ❌ Stack trace:', error.stack)
      
    }
  }

  acknowledgeSubscription(event) {
    // Prevent default link behavior if it's a link
    if (event.target.tagName === 'A' || event.target.closest('a')) {
      // Let the link navigate normally, but also acknowledge
      this.sendAcknowledgment()
      return true
    } else {
      // For close button, prevent default and acknowledge
      event.preventDefault()
      this.sendAcknowledgment()
      
      // Hide the alert
      const alert = this.element
      if (alert) {
        const bsAlert = bootstrap.Alert.getOrCreateInstance(alert)
        bsAlert.close()
      }
    }
  }

  sendAcknowledgment() {
    fetch('/acknowledge_subscription_status', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-CSRF-Token': document.querySelector('[name="csrf-token"]').content
      },
      body: JSON.stringify({
        user_id: this.userIdValue
      })
    }).catch(error => {
      console.error('Failed to acknowledge subscription status:', error)
    })
  }

  setupMobileSidebar() {
    
    // Try multiple ways to find the elements
    const sidebar = document.getElementById('sidebar')
    
    // Also try querySelector as backup
    const sidebarBackup = document.querySelector('#sidebar')
    
    
    // Check if elements exist in DOM at all
    
    if (sidebarToggle && sidebar) {
      
      // Create backdrop if it doesn't exist
      let backdrop = document.querySelector('.sidebar-backdrop')
      if (!backdrop) {
        backdrop = document.createElement('div')
        backdrop.className = 'sidebar-backdrop'
        document.body.appendChild(backdrop)
      } else {
      }
      
      // Remove any existing event listeners
      const newToggle = sidebarToggle.cloneNode(true)
      sidebarToggle.parentNode.replaceChild(newToggle, sidebarToggle)
      
      // Handle sidebar toggle with enhanced touch support
      newToggle.addEventListener('click', (e) => {
        e.preventDefault()
        e.stopPropagation()
        const isShown = sidebar.classList.contains('show')
        
        
        if (isShown) {
          this.hideMobileSidebar()
        } else {
          this.showMobileSidebar()
        }
      })
      
      newToggle.addEventListener('touchend', (e) => {
        e.preventDefault()
        e.stopPropagation()
        const isShown = sidebar.classList.contains('show')
        
        if (isShown) {
          this.hideMobileSidebar()
        } else {
          this.showMobileSidebar()
        }
      })
      
      // Handle backdrop click
      backdrop.addEventListener('click', () => {
        this.hideMobileSidebar()
      })
      
      // Handle backdrop touch
      backdrop.addEventListener('touchend', (e) => {
        e.preventDefault()
        this.hideMobileSidebar()
      })
      
      // Handle escape key
      document.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && sidebar.classList.contains('show')) {
          this.hideMobileSidebar()
        }
      })
      
      // Handle swipe to close
      this.setupSwipeToClose(sidebar)
    } else {
      
      // Fallback: try to setup with any available hamburger button
      this.setupFallbackMobileSidebar()
    }
  }

  setupFallbackMobileSidebar() {
    
    // Find any navbar toggler (hamburger button)
    const toggles = document.querySelectorAll('.navbar-toggler')
    const sidebars = document.querySelectorAll('.sidebar')
    
    
    if (toggles.length > 0 && sidebars.length > 0) {
      const toggle = toggles[0]
      const sidebar = sidebars[0]
      
      
      // Remove existing event listeners
      const newToggle = toggle.cloneNode(true)
      toggle.parentNode.replaceChild(newToggle, toggle)
      
      // Create backdrop
      let backdrop = document.querySelector('.sidebar-backdrop')
      if (!backdrop) {
        backdrop = document.createElement('div')
        backdrop.className = 'sidebar-backdrop'
        document.body.appendChild(backdrop)
      }
      
      // Add click handler
      newToggle.addEventListener('click', (e) => {
        e.preventDefault()
        e.stopPropagation()
        
        
        const isShown = sidebar.classList.contains('show')
        
        if (isShown) {
          sidebar.classList.remove('show')
          backdrop.classList.remove('show')
          document.body.style.overflow = ''
        } else {
          sidebar.classList.add('show')
          backdrop.classList.add('show')
          document.body.style.overflow = 'hidden'
        }
      })
      
      // Backdrop click to close
      backdrop.addEventListener('click', () => {
        sidebar.classList.remove('show')
        backdrop.classList.remove('show')
        document.body.style.overflow = ''
      })
      
    } else {
    }
  }

  showMobileSidebar() {
    const sidebar = document.getElementById('sidebar')
    const backdrop = document.querySelector('.sidebar-backdrop')
    
    if (sidebar && backdrop) {
      sidebar.classList.add('show')
      backdrop.classList.add('show')
      document.body.style.overflow = 'hidden'
      
      // Add ARIA attributes for accessibility
      sidebar.setAttribute('aria-hidden', 'false')
      backdrop.setAttribute('aria-hidden', 'false')
    }
  }

  hideMobileSidebar() {
    const sidebar = document.getElementById('sidebar')
    const backdrop = document.querySelector('.sidebar-backdrop')
    
    if (sidebar && backdrop) {
      sidebar.classList.remove('show')
      backdrop.classList.remove('show')
      document.body.style.overflow = ''
      
      // Add ARIA attributes for accessibility
      sidebar.setAttribute('aria-hidden', 'true')
      backdrop.setAttribute('aria-hidden', 'true')
    }
  }

  setupSwipeToClose(sidebar) {
    let startX = 0
    let currentX = 0
    let isDragging = false
    
    sidebar.addEventListener('touchstart', (e) => {
      startX = e.touches[0].clientX
      isDragging = true
    }, { passive: true })
    
    sidebar.addEventListener('touchmove', (e) => {
      if (!isDragging) return
      currentX = e.touches[0].clientX
      const deltaX = startX - currentX
      
      // Only allow swipe left to close
      if (deltaX > 0) {
        const translateX = Math.min(deltaX, sidebar.offsetWidth)
        sidebar.style.transform = `translateX(-${translateX}px)`
      }
    }, { passive: true })
    
    sidebar.addEventListener('touchend', (e) => {
      if (!isDragging) return
      isDragging = false
      
      const deltaX = startX - currentX
      sidebar.style.transform = ''
      
      // Close if swiped more than 50px or 30% of width
      if (deltaX > 50 || deltaX > sidebar.offsetWidth * 0.3) {
        this.hideMobileSidebar()
      }
    }, { passive: true })
  }

  syncConnectionStatus() {
    const mainStatus = document.getElementById('connection-status-indicator')
    
      
      // Copy the connection dot color
      const mainDot = mainStatus.querySelector('.connection-dot')
      
        const mainColor = window.getComputedStyle(mainDot).backgroundColor
      }
    }
  }
} 
