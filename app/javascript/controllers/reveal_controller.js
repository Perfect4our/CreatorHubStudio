import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static values = { once: { type: Boolean, default: true }, threshold: { default: 0.2 } }
  connect() {
    this.element.classList.add("reveal")
    this.observer = new IntersectionObserver(entries => {
      entries.forEach(e => {
        if (e.isIntersecting) {
          this.element.classList.add("in-view")
          this.element.dispatchEvent(new CustomEvent("in-view"))
          if (this.onceValue) this.observer.disconnect()
        }
      })
    }, { threshold: this.thresholdValue })
    this.observer.observe(this.element)
  }
  disconnect(){ this.observer?.disconnect() }
}
