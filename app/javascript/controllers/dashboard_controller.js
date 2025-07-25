import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { userId: String }

  connect() {
    this.syncConnectionStatus()
    this.setupMobileSidebar()
    
    // Sync connection status between main and mobile elements
    const mainStatus = document.getElementById('connection-status-indicator')
    if (mainStatus) {
      const observer = new MutationObserver(() => this.syncConnectionStatus())
      observer.observe(mainStatus, { 
        attributes: true, 
        attributeFilter: ['class'] 
      })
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
    const sidebarToggle = document.getElementById('mobileSidebarToggle')
    const sidebar = document.getElementById('sidebar')
    
    if (sidebarToggle && sidebar) {
      console.log('📱 Setting up mobile sidebar functionality')
      
      // Create backdrop if it doesn't exist
      let backdrop = document.querySelector('.sidebar-backdrop')
      if (!backdrop) {
        backdrop = document.createElement('div')
        backdrop.className = 'sidebar-backdrop'
        document.body.appendChild(backdrop)
        console.log('📱 Created mobile sidebar backdrop')
      }
      
      // Remove any existing event listeners
      const newToggle = sidebarToggle.cloneNode(true)
      sidebarToggle.parentNode.replaceChild(newToggle, sidebarToggle)
      
      // Handle sidebar toggle with enhanced touch support
      newToggle.addEventListener('click', (e) => {
        e.preventDefault()
        e.stopPropagation()
        const isShown = sidebar.classList.contains('show')
        
        console.log('📱 Hamburger menu clicked, sidebar shown:', isShown)
        
        if (isShown) {
          this.hideMobileSidebar()
        } else {
          this.showMobileSidebar()
        }
      })
      
      // Handle touch events for better mobile responsiveness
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
      console.log('📱 Mobile sidebar elements not found')
    }
  }

  showMobileSidebar() {
    const sidebar = document.getElementById('sidebar')
    const backdrop = document.querySelector('.sidebar-backdrop')
    
    if (sidebar && backdrop) {
      console.log('📱 Showing mobile sidebar')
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
      console.log('📱 Hiding mobile sidebar')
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
    const mobileStatus = document.getElementById('mobile-connection-status-indicator')
    
    if (mainStatus && mobileStatus) {
      // Copy classes from main status to mobile status
      mobileStatus.className = mainStatus.className
      
      // Copy the connection dot color
      const mainDot = mainStatus.querySelector('.connection-dot')
      const mobileDot = mobileStatus.querySelector('.connection-dot')
      
      if (mainDot && mobileDot) {
        const mainColor = window.getComputedStyle(mainDot).backgroundColor
        mobileDot.style.backgroundColor = mainColor
      }
    }
  }
} 