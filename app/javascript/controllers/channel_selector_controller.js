import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="channel-selector"
export default class extends Controller {
  static targets = ["button", "dropdown", "selected"]

  connect() {
    // Close dropdown when clicking outside
    this.boundCloseOnOutsideClick = this.closeOnOutsideClick.bind(this)
    document.addEventListener('click', this.boundCloseOnOutsideClick)
  }

  disconnect() {
    document.removeEventListener('click', this.boundCloseOnOutsideClick)
  }

  toggleDropdown(event) {
    event.preventDefault()
    event.stopPropagation()
    
    const dropdown = this.dropdownTarget
    const button = this.buttonTarget
    
    if (dropdown.classList.contains('show')) {
      this.closeDropdown()
    } else {
      this.openDropdown()
    }
  }

  openDropdown() {
    const dropdown = this.dropdownTarget
    const button = this.buttonTarget
    
    dropdown.classList.add('show')
    button.setAttribute('aria-expanded', 'true')
    
    // Focus first item for accessibility
    const firstItem = dropdown.querySelector('.channel-selector-item')
    if (firstItem) {
      firstItem.focus()
    }
  }

  closeDropdown() {
    const dropdown = this.dropdownTarget
    const button = this.buttonTarget
    
    dropdown.classList.remove('show')
    button.setAttribute('aria-expanded', 'false')
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) {
      this.closeDropdown()
    }
  }

  // Handle keyboard navigation
  keydown(event) {
    const dropdown = this.dropdownTarget
    if (!dropdown.classList.contains('show')) return

    const items = Array.from(dropdown.querySelectorAll('.channel-selector-item'))
    const currentIndex = items.indexOf(document.activeElement)

    switch (event.key) {
      case 'Escape':
        event.preventDefault()
        this.closeDropdown()
        this.buttonTarget.focus()
        break
      case 'ArrowDown':
        event.preventDefault()
        const nextIndex = Math.min(currentIndex + 1, items.length - 1)
        items[nextIndex]?.focus()
        break
      case 'ArrowUp':
        event.preventDefault()
        const prevIndex = Math.max(currentIndex - 1, 0)
        items[prevIndex]?.focus()
        break
      case 'Enter':
      case ' ':
        if (document.activeElement.classList.contains('channel-selector-item')) {
          event.preventDefault()
          document.activeElement.click()
        }
        break
    }
  }
}