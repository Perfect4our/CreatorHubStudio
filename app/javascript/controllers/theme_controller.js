import { Controller } from "@hotwired/stimulus"

// Manages theme switching between light and dark modes
export default class extends Controller {
  static targets = ["toggle"]
  
  connect() {
    this.initializeTheme()
    this.setupEventListeners()
    console.log("🎨 Theme controller connected")
  }
  
  disconnect() {
    this.cleanupEventListeners()
  }
  
  setupEventListeners() {
    // Bind the function to maintain context
    this.turboLoadHandler = this.initializeTheme.bind(this)
    
    // Use turbo:load for production compatibility instead of DOMContentLoaded
    document.addEventListener('turbo:load', this.turboLoadHandler)
  }
  
  cleanupEventListeners() {
    if (this.turboLoadHandler) {
      document.removeEventListener('turbo:load', this.turboLoadHandler)
    }
  }
  
  initializeTheme() {
    // Get saved theme or default to light
    const savedTheme = localStorage.getItem('theme') || 'light'
    this.setTheme(savedTheme)
    this.updateToggleState()
  }
  
  toggle() {
    const currentTheme = document.documentElement.getAttribute('data-theme') || 'light'
    const newTheme = currentTheme === 'light' ? 'dark' : 'light'
    
    this.setTheme(newTheme)
    this.updateToggleState()
    
    // Save preference
    localStorage.setItem('theme', newTheme)
    
    console.log(`🎨 Theme switched to: ${newTheme}`)
  }
  
  setTheme(theme) {
    document.documentElement.setAttribute('data-theme', theme)
    
    // Update body class for compatibility
    document.body.classList.toggle('dark-theme', theme === 'dark')
    
    // Dispatch custom event for other components
    document.dispatchEvent(new CustomEvent('theme-changed', { 
      detail: { theme } 
    }))
  }
  
  updateToggleState() {
    const currentTheme = document.documentElement.getAttribute('data-theme') || 'light'
    
    this.toggleTargets.forEach(toggle => {
      const icon = toggle.querySelector('i')
      if (icon) {
        if (currentTheme === 'dark') {
          icon.className = 'fas fa-sun'
          toggle.setAttribute('title', 'Switch to light mode')
        } else {
          icon.className = 'fas fa-moon'
          toggle.setAttribute('title', 'Switch to dark mode')
        }
      }
    })
  }
}

// Initialize theme immediately for production compatibility
// Use turbo:load instead of DOMContentLoaded
document.addEventListener('turbo:load', () => {
  // Only initialize if not already done by Stimulus controller
  if (!document.querySelector('[data-controller*="theme"]')) {
    const savedTheme = localStorage.getItem('theme') || 'light'
    document.documentElement.setAttribute('data-theme', savedTheme)
    document.body.classList.toggle('dark-theme', savedTheme === 'dark')
  }
})
