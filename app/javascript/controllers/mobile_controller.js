import { Controller } from "@hotwired/stimulus"

// Global mobile optimizations and touch interactions
export default class extends Controller {
  connect() {
    console.log('📱 Mobile controller connected successfully')
    console.log('📱 User agent:', navigator.userAgent)
    console.log('📱 Screen dimensions:', window.innerWidth, 'x', window.innerHeight)
    
    this.setupGlobalMobileOptimizations()
    this.setupTouchInteractions()
    this.setupKeyboardHandling()
    this.setupOrientationHandling()
  }

  setupGlobalMobileOptimizations() {
    // Prevent 300ms click delay on mobile
    if ('ontouchstart' in window) {
      document.addEventListener('touchstart', function() {}, { passive: true })
    }

    // Improve scroll performance
    if (CSS.supports('scroll-behavior', 'smooth')) {
      document.documentElement.style.scrollBehavior = 'smooth'
    }

    // Disable pull-to-refresh on mobile browsers
    document.body.style.overscrollBehavior = 'none'

    // Add safe area support for notched devices
    if (window.CSS && CSS.env) {
      document.documentElement.style.setProperty('--safe-area-inset-top', 'env(safe-area-inset-top)')
      document.documentElement.style.setProperty('--safe-area-inset-bottom', 'env(safe-area-inset-bottom)')
      document.documentElement.style.setProperty('--safe-area-inset-left', 'env(safe-area-inset-left)')
      document.documentElement.style.setProperty('--safe-area-inset-right', 'env(safe-area-inset-right)')
    }

    // Handle viewport height changes on mobile (keyboard appearance)
    this.setupViewportHeightFix()
  }

  setupViewportHeightFix() {
    // Fix viewport height issues on mobile
    const setVh = () => {
      const vh = window.innerHeight * 0.01
      document.documentElement.style.setProperty('--vh', `${vh}px`)
    }

    setVh()
    window.addEventListener('resize', setVh, { passive: true })
    window.addEventListener('orientationchange', () => {
      setTimeout(setVh, 100)
    }, { passive: true })
  }

  setupTouchInteractions() {
    // Add touch feedback for interactive elements
    const interactiveElements = document.querySelectorAll('button, .btn, a, input[type="submit"], .nav-link')
    
    interactiveElements.forEach(element => {
      this.addTouchFeedback(element)
    })

    // Handle touch events for better responsiveness
    this.setupTouchHandlers()
  }

  addTouchFeedback(element) {
    let touchTimer

    element.addEventListener('touchstart', (e) => {
      element.classList.add('touch-active')
      
      // Clear any existing timer
      if (touchTimer) {
        clearTimeout(touchTimer)
      }
    }, { passive: true })

    element.addEventListener('touchend', (e) => {
      // Remove touch feedback after a short delay
      touchTimer = setTimeout(() => {
        element.classList.remove('touch-active')
      }, 150)
    }, { passive: true })

    element.addEventListener('touchcancel', (e) => {
      element.classList.remove('touch-active')
      if (touchTimer) {
        clearTimeout(touchTimer)
      }
    }, { passive: true })
  }

  setupTouchHandlers() {
    // Global touch handlers for improved mobile experience
    let lastTap = 0

    document.addEventListener('touchend', (e) => {
      const currentTime = new Date().getTime()
      const tapLength = currentTime - lastTap
      
      // Prevent double-tap zoom on most elements
      if (tapLength < 500 && tapLength > 0) {
        e.preventDefault()
      }
      
      lastTap = currentTime
    }, { passive: false })
  }

  setupKeyboardHandling() {
    // Handle virtual keyboard appearance/disappearance
    let initialViewportHeight = window.innerHeight

    window.addEventListener('resize', () => {
      const currentHeight = window.innerHeight
      const heightDifference = initialViewportHeight - currentHeight

      // If height reduced by more than 150px, likely keyboard is open
      if (heightDifference > 150) {
        document.body.classList.add('keyboard-open')
        this.handleKeyboardOpen()
      } else {
        document.body.classList.remove('keyboard-open')
        this.handleKeyboardClose()
      }
    }, { passive: true })
  }

  handleKeyboardOpen() {
    // Ensure focused input is visible when keyboard opens
    const activeElement = document.activeElement
    
    if (activeElement && (activeElement.tagName === 'INPUT' || activeElement.tagName === 'TEXTAREA')) {
      setTimeout(() => {
        activeElement.scrollIntoView({ 
          behavior: 'smooth', 
          block: 'center',
          inline: 'nearest'
        })
      }, 300)
    }
  }

  handleKeyboardClose() {
    // Restore scroll position when keyboard closes
    window.scrollTo({ top: 0, behavior: 'smooth' })
  }

  setupOrientationHandling() {
    // Handle orientation changes
    window.addEventListener('orientationchange', () => {
      // Force a repaint to fix layout issues
      setTimeout(() => {
        document.body.style.height = 'auto'
        
        // Trigger window resize event
        window.dispatchEvent(new Event('resize'))
      }, 100)
    }, { passive: true })
  }

  // Helper method to check if device is mobile
  static isMobileDevice() {
    return window.innerWidth <= 768 || /Mobile|Android|iPad|iPhone|iPod/.test(navigator.userAgent)
  }

  // Helper method to add mobile-specific classes
  static addMobileClasses() {
    if (this.isMobileDevice()) {
      document.body.classList.add('mobile-device')
      
      if (/iPad|iPhone|iPod/.test(navigator.userAgent)) {
        document.body.classList.add('ios-device')
      }
      
      if (/Android/.test(navigator.userAgent)) {
        document.body.classList.add('android-device')
      }
    }
  }

  // Toggle mobile sidebar
  toggleSidebar() {
    console.log('🍔 Mobile sidebar toggle clicked');
    const sidebar = document.getElementById('sidebar');
    let backdrop = document.getElementById('mobileBackdrop');
    
    // Create backdrop if it doesn't exist
    if (!backdrop) {
      console.log('🍔 Creating missing backdrop');
      backdrop = document.createElement('div');
      backdrop.id = 'mobileBackdrop';
      backdrop.className = 'mobile-backdrop';
      document.body.appendChild(backdrop);
      
      // Add click handler to new backdrop
      backdrop.addEventListener('click', function() {
        console.log('🍔 Backdrop clicked');
        sidebar.classList.remove('mobile-open');
        backdrop.classList.remove('show');
        document.body.style.overflow = '';
      });
    }
    
    if (sidebar) {
      const isOpen = sidebar.classList.contains('mobile-open');
      console.log('🍔 Current state - isOpen:', isOpen);
      
      if (isOpen) {
        sidebar.classList.remove('mobile-open');
        backdrop.classList.remove('show');
        document.body.style.overflow = '';
        console.log('🍔 Menu closed');
      } else {
        sidebar.classList.add('mobile-open');
        backdrop.classList.add('show');
        document.body.style.overflow = 'hidden';
        console.log('🍔 Menu opened');
      }
    } else {
      console.error('🍔 Sidebar not found!');
    }
  }
}

// Initialize mobile classes immediately
document.addEventListener('DOMContentLoaded', () => {
  MobileController.addMobileClasses()
}) 