import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="magnetic-button"
export default class extends Controller {
  static targets = []

  connect() {
    this.originalTransform = this.element.style.transform
    this.rect = this.element.getBoundingClientRect()
  }

  enter(event) {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      return
    }

    this.rect = this.element.getBoundingClientRect()
    this.centerX = this.rect.left + this.rect.width / 2
    this.centerY = this.rect.top + this.rect.height / 2
    
    this.element.style.transition = 'transform 0.2s ease'
    this.updatePosition(event)
  }

  leave(event) {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      return
    }

    this.element.style.transition = 'transform 0.4s ease'
    this.element.style.transform = this.originalTransform || 'translate(0, 0)'
  }

  updatePosition(event) {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      return
    }

    const mouseX = event.clientX
    const mouseY = event.clientY

    // Calculate the distance from the center
    const deltaX = (mouseX - this.centerX) * 0.1 // Reduced multiplier for subtlety
    const deltaY = (mouseY - this.centerY) * 0.1

    // Apply the magnetic effect
    this.element.style.transform = `translate(${deltaX}px, ${deltaY}px)`
  }

  // Optional: Add mouse move tracking while hovering
  mousemove(event) {
    if (this.element.matches(':hover')) {
      this.updatePosition(event)
    }
  }

  disconnect() {
    this.element.style.transform = this.originalTransform || ''
    this.element.style.transition = ''
  }
}