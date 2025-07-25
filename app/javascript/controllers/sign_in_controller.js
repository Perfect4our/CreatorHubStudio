import { Controller } from "@hotwired/stimulus"

// Handles SPA-style sign-in via fetch/XHR with mobile optimizations
export default class extends Controller {
  static targets = ["email", "password", "remember", "error"]

  connect() {
    console.log('🔐 Sign-in controller connected')
    
    // Intercept form submit
    this.element.addEventListener('submit', this.submit.bind(this))
    
    // Add mobile-specific optimizations
    this.setupMobileOptimizations()
  }

  setupMobileOptimizations() {
    // Prevent zoom on iOS when focusing inputs
    if (/iPad|iPhone|iPod/.test(navigator.userAgent)) {
      const inputs = this.element.querySelectorAll('input')
      inputs.forEach(input => {
        input.addEventListener('focus', () => {
          input.style.fontSize = '16px'
        })
        input.addEventListener('blur', () => {
          input.style.fontSize = ''
        })
      })
    }
    
    // Add haptic feedback on mobile if supported
    const submitButton = this.element.querySelector('input[type="submit"], button[type="submit"]')
    if (submitButton && 'vibrate' in navigator) {
      submitButton.addEventListener('click', () => {
        navigator.vibrate(50) // Light haptic feedback
      })
    }
    
    // Improve focus management for mobile
    this.setupMobileFocus()
  }

  setupMobileFocus() {
    const isMobile = window.innerWidth <= 768 || /Mobile|Android|iPad|iPhone|iPod/.test(navigator.userAgent)
    
    if (isMobile) {
      // Auto-focus first input on mobile (with delay to ensure keyboard doesn't interfere)
      setTimeout(() => {
        if (this.hasEmailTarget) {
          this.emailTarget.focus()
        }
      }, 300)
      
      // Handle Enter key navigation between fields
      if (this.hasEmailTarget && this.hasPasswordTarget) {
        this.emailTarget.addEventListener('keydown', (e) => {
          if (e.key === 'Enter') {
            e.preventDefault()
            this.passwordTarget.focus()
          }
        })
      }
    }
  }

  submit(event) {
    event.preventDefault()
    this.clearError()
    this.showLoading()

    const url = this.element.action
    const email = this.emailTarget.value.trim()
    const password = this.passwordTarget.value
    const remember = this.hasRememberTarget ? this.rememberTarget.checked : false
    const csrfToken = document.querySelector('meta[name="csrf-token"]').content

    // Add haptic feedback for mobile
    if ('vibrate' in navigator) {
      navigator.vibrate(30)
    }

    fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-CSRF-Token': csrfToken
      },
      body: JSON.stringify({ user: { email, password, remember_me: remember } })
    })
    .then(response => {
      return response.json().then(json => {
        if (!response.ok) throw new Error(json.error || 'Login failed')
        return json
      })
    })
    .then(data => {
      if (data.success) {
        this.showSuccess()
        // Add small delay for mobile feedback
        setTimeout(() => {
          window.location.href = data.redirect
        }, 300)
      } else {
        this.displayError(data.error || 'Invalid credentials')
        this.hideLoading()
      }
    })
    .catch(error => {
      this.displayError(error.message)
      this.hideLoading()
      
      // Error haptic feedback
      if ('vibrate' in navigator) {
        navigator.vibrate([100, 50, 100])
      }
    })
  }

  showLoading() {
    const loadingEl = document.getElementById('auth-loading')
    const submitButton = this.element.querySelector('input[type="submit"], button[type="submit"]')
    
    if (loadingEl) {
      loadingEl.classList.remove('d-none')
    }
    
    if (submitButton) {
      submitButton.disabled = true
      submitButton.textContent = 'Signing in...'
    }
  }

  hideLoading() {
    const loadingEl = document.getElementById('auth-loading')
    const submitButton = this.element.querySelector('input[type="submit"], button[type="submit"]')
    
    if (loadingEl) {
      loadingEl.classList.add('d-none')
    }
    
    if (submitButton) {
      submitButton.disabled = false
      submitButton.textContent = 'Sign in'
    }
  }

  showSuccess() {
    const loadingEl = document.getElementById('auth-loading')
    if (loadingEl) {
      loadingEl.innerHTML = `
        <div class="text-success">
          <i class="fas fa-check-circle me-2"></i>
          <span>Success! Redirecting...</span>
        </div>
      `
    }
    
    // Success haptic feedback
    if ('vibrate' in navigator) {
      navigator.vibrate([50, 50, 50])
    }
  }

  displayError(message) {
    const errorEl = document.getElementById('auth-error')
    const errorMessageEl = document.getElementById('auth-error-message')
    
    if (errorEl && errorMessageEl) {
      errorMessageEl.textContent = message
      errorEl.classList.remove('d-none')
      
      // Scroll error into view on mobile
      if (window.innerWidth <= 768) {
        errorEl.scrollIntoView({ behavior: 'smooth', block: 'center' })
      }
    } else if (this.hasErrorTarget) {
      this.errorTarget.textContent = message
      this.errorTarget.classList.remove('d-none')
    } else {
      alert(message)
    }
  }

  clearError() {
    const errorEl = document.getElementById('auth-error')
    const errorMessageEl = document.getElementById('auth-error-message')
    
    if (errorEl && errorMessageEl) {
      errorMessageEl.textContent = ''
      errorEl.classList.add('d-none')
    }
    
    if (this.hasErrorTarget) {
      this.errorTarget.textContent = ''
      this.errorTarget.classList.add('d-none')
    }
  }
} 