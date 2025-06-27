import { Controller } from "@hotwired/stimulus"

// Manages theme switching between light and dark modes
export default class extends Controller {
  static targets = ["toggle"]
  
  connect() {
    console.log("🌙 Theme controller connected - Clean implementation")
    this.initializeTheme()
  }
  
  initializeTheme() {
    // Get saved theme or default to light
    const savedTheme = localStorage.getItem('theme') || 'light'
    this.applyTheme(savedTheme)
    this.updateToggleStates()
  }
  
  toggle() {
    const currentTheme = document.documentElement.getAttribute('data-theme') || 'light'
    const newTheme = currentTheme === 'light' ? 'dark' : 'light'
    
    this.applyTheme(newTheme)
    this.updateToggleStates()
    
    // Save preference
    localStorage.setItem('theme', newTheme)
    
    console.log(`🌙 Theme switched to: ${newTheme}`)
  }
  
  applyTheme(theme) {
    // Set the data attribute
    document.documentElement.setAttribute('data-theme', theme)
    
    // Load or remove dark mode styles
    if (theme === 'dark') {
      this.loadDarkModeStyles()
    } else {
      this.removeDarkModeStyles()
    }
    
    // Dispatch custom event for other components
    document.dispatchEvent(new CustomEvent('theme-changed', { 
      detail: { theme } 
    }))
  }
  
  loadDarkModeStyles() {
    // Check if dark mode styles are already loaded
    if (document.getElementById('dark-mode-styles')) {
      return // Already loaded
    }

    // Fetch and inject the dark mode partial
    fetch('/shared/dark_mode_styles', {
      headers: {
        'Accept': 'text/html',
        'X-Requested-With': 'XMLHttpRequest'
      }
    })
    .then(response => response.text())
    .then(html => {
      // Create a temporary container to parse the HTML
      const temp = document.createElement('div')
      temp.innerHTML = html
      
      // Extract the style element
      const styleElement = temp.querySelector('#dark-mode-styles')
      if (styleElement) {
        document.head.appendChild(styleElement)
        console.log('🌙 Dark mode styles loaded')
      }
    })
    .catch(error => {
      console.error('Failed to load dark mode styles:', error)
      // Fallback: add basic dark mode class
      document.body.classList.add('dark-theme')
    })
  }
  
  removeDarkModeStyles() {
    // Remove dark mode styles
    const darkModeStyles = document.getElementById('dark-mode-styles')
    if (darkModeStyles) {
      darkModeStyles.remove()
      console.log('🌙 Dark mode styles removed')
    }
    
    // Remove any fallback classes
    document.body.classList.remove('dark-theme')
  }
  
  updateToggleStates() {
    const currentTheme = document.documentElement.getAttribute('data-theme') || 'light'
    
    this.toggleTargets.forEach(toggle => {
      if (toggle.type === 'checkbox') {
        toggle.checked = currentTheme === 'dark'
      } else {
        // For button toggles, update icon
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
      }
    })
  }
}

// Initialize theme immediately on page load
document.addEventListener('turbo:load', () => {
  // Apply saved theme immediately to prevent flash
  const savedTheme = localStorage.getItem('theme') || 'light'
  document.documentElement.setAttribute('data-theme', savedTheme)
  
  // If dark theme, load styles immediately
  if (savedTheme === 'dark') {
    // Check if we need to load dark mode styles
    if (!document.getElementById('dark-mode-styles')) {
      // Add a temporary basic dark class while styles load
      document.body.classList.add('dark-theme-loading')
    }
  }
})
