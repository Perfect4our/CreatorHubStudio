import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  connect() {
    this.element.style.transformStyle = "preserve-3d";
    this.element.style.transition = "transform 0.2s ease-out";
    this.maxTilt = 8; // Maximum tilt angle
  }

  onMove(event) {
    const rect = this.element.getBoundingClientRect();
    const x = event.clientX - rect.left;
    const y = event.clientY - rect.top;

    const centerX = rect.width / 2;
    const centerY = rect.height / 2;

    // Calculate rotation with smoother scaling
    const rotateX = ((y - centerY) / centerY) * -this.maxTilt;
    const rotateY = ((x - centerX) / centerX) * this.maxTilt;

    // Add slight perspective and scale
    this.element.style.transform = 
      `perspective(1000px) rotateX(${rotateX}deg) rotateY(${rotateY}deg) scale3d(1.02, 1.02, 1.02) translateZ(10px)`;
  }

  off() {
    this.element.style.transform = 
      "perspective(1000px) rotateX(0deg) rotateY(0deg) scale3d(1, 1, 1) translateZ(0px)";
  }
}