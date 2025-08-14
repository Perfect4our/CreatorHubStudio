import { Controller } from "@hotwired/stimulus"

// Dashboard Theme Controller - Only applies to logged-in dashboard pages
// Does NOT affect homepage, sign-in, sign-up, or pricing pages
export default class extends Controller {
  static targets = ["toggle"]
  static values = { 
    theme: String 
  }

  connect() {
    // Only operates on dashboard pages - does not affect public pages
    const storedTheme = this.getStoredTheme()
    const initialTheme = storedTheme || 'dark' // Default to dark if no preference
    
    console.log(`🎨 Dashboard theme controller connected`)
    
    this.setTheme(initialTheme)
  }

  // Set theme and store preference
  setTheme(theme) {
    this.themeValue = theme
    document.documentElement.setAttribute('data-theme', theme)
    localStorage.setItem('theme-preference', theme)
    
    // Update any theme toggle buttons
    this.updateToggleButtons(theme)
    
    // Dispatch theme change event for other components
    this.dispatch('changed', { detail: { theme } })
    

  }

  // Get stored theme preference
  getStoredTheme() {
    return localStorage.getItem('theme-preference')
  }

  // Toggle between light and dark (when dark mode is implemented)
  toggle(event) {
    const currentTheme = this.themeValue || 'dark'
    const newTheme = currentTheme === 'light' ? 'dark' : 'light'
    this.setTheme(newTheme)
  }

  // Update toggle button states
  updateToggleButtons(theme) {
    this.toggleTargets.forEach(button => {
      const isLight = theme === 'light'
      const isDark = theme === 'dark'
      
      // Handle checkbox inputs (form switches)
      if (button.type === 'checkbox') {
        button.checked = isDark // Dark mode switch is checked when dark mode is active

      }
      
      // Set ARIA attributes for accessibility
      button.setAttribute('aria-pressed', isDark ? 'true' : 'false')
      
      // Update button text/icon if needed
      const lightText = button.dataset.lightText || '🌙'
      const darkText = button.dataset.darkText || '☀️'
      
      if (button.querySelector('.theme-icon')) {
        button.querySelector('.theme-icon').textContent = isLight ? lightText : darkText
      }
      
      // Update label icons if they exist
      const label = button.nextElementSibling || button.previousElementSibling
      if (label && label.tagName === 'LABEL') {
        const icon = label.querySelector('i')
        if (icon) {
          icon.className = isDark ? 'fas fa-moon' : 'fas fa-sun'
        }
      }
    })
  }

  // Respond to system theme changes
  handleSystemThemeChange() {
    if (!this.getStoredTheme()) {
      const systemTheme = window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
      this.setTheme(systemTheme)
    }
  }

  // Called when controller is added to DOM
  themeValueChanged() {
    if (this.hasThemeValue) {
      document.documentElement.setAttribute('data-theme', this.themeValue)
    }
  }

  // Manual method to refresh toggle states (useful for debugging)
  refreshToggles() {
    this.updateToggleButtons(this.themeValue || 'dark')
  }

  // Method to check current theme state
  getCurrentTheme() {
    return this.themeValue || 'dark'
  }

  disconnect() {
  }
}