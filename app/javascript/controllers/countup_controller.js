import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static values = { 
    to: Number, 
    duration: { default: 2500 },
    format: { default: "number" }, // number, percentage, currency
    suffix: { default: "" }
  }
  
  connect() {
    this.hasAnimated = false;
    
    // Start animation when element comes into view
    this.observer = new IntersectionObserver((entries) => {
      entries.forEach(entry => {
        if (entry.isIntersecting && !this.hasAnimated) {
          this.hasAnimated = true;
          setTimeout(() => this.startAnimation(), 200);
        }
      });
    }, { threshold: 0.3 });
    
    this.observer.observe(this.element);
  }
  
  disconnect() {
    if (this.observer) {
      this.observer.disconnect();
    }
  }
  
  startAnimation() {
    const start = performance.now();
    const from = 0;
    const to = this.toValue;
    
    const formatNumber = (num) => {
      let formatted;
      
      if (this.formatValue === "percentage") {
        formatted = num.toFixed(1) + "%";
      } else if (this.formatValue === "currency") {
        if (num >= 1000000) {
          formatted = "$" + (num / 1000000).toFixed(1) + "M";
        } else if (num >= 1000) {
          formatted = "$" + (num / 1000).toFixed(1) + "K";
        } else {
          formatted = "$" + Math.round(num);
        }
      } else {
        // Regular number formatting
        if (num >= 1000000000) {
          formatted = (num / 1000000000).toFixed(1) + "B";
        } else if (num >= 1000000) {
          formatted = (num / 1000000).toFixed(1) + "M";
        } else if (num >= 1000) {
          formatted = (num / 1000).toFixed(1) + "K";
        } else {
          formatted = Math.round(num).toString();
        }
      }
      
      return formatted + this.suffixValue;
    };

    const step = (timestamp) => {
      const elapsed = timestamp - start;
      const progress = Math.min(elapsed / this.durationValue, 1);
      
      // Smooth easing function
      const eased = progress < 0.5 
        ? 4 * progress * progress * progress 
        : 1 - Math.pow(-2 * progress + 2, 3) / 2;
      
      const current = from + (to - from) * eased;
      this.element.textContent = formatNumber(current);
      
      if (progress < 1) {
        requestAnimationFrame(step);
      }
    };

    requestAnimationFrame(step);
  }
}