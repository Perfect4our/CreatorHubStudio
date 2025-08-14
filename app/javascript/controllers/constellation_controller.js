import { Controller } from "@hotwired/stimulus";

/**
 * Constellation Network Animation Controller
 * 
 * Density: ~0.0002-0.0003 nodes per px² (tune via DENSITY constant)
 * Max Distance: 140px for line connections
 * Speed: Very slow drift with gentle mouse influence
 * Performance: RAF loop with intersection observer, capped DPR
 */
export default class extends Controller {
  static targets = [];
  
  // Configuration constants
  DENSITY = 0.0003; // nodes per pixel² - slightly more dense
  MAX_DISTANCE = 160;
  NODE_RADIUS = 2.5;
  NODE_SPEED = 0.4;
  MOUSE_INFLUENCE = 100;
  MOUSE_FORCE = 0.2;

  connect() {
    // Check for reduced motion preference
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      this.element.style.display = 'none';
      return;
    }

    this.setupCanvas();
    this.setupNodes();
    this.setupIntersectionObserver();
    this.setupEventListeners();
    this.startAnimation();
  }

  disconnect() {
    this.cleanup();
  }

  setupCanvas() {
    // Create canvas element
    this.canvas = document.createElement('canvas');
    this.ctx = this.canvas.getContext('2d');
    this.element.appendChild(this.canvas);

    // Set canvas size with device pixel ratio optimization
    this.dpr = Math.min(window.devicePixelRatio || 1, 2); // Cap at 2x to avoid overdraw
    this.resizeCanvas();

    // Canvas styles
    this.canvas.style.width = '100%';
    this.canvas.style.height = '100%';
    this.canvas.style.display = 'block';
  }

  resizeCanvas() {
    const rect = this.element.getBoundingClientRect();
    this.width = rect.width;
    this.height = rect.height;

    // Set actual canvas size accounting for device pixel ratio
    this.canvas.width = this.width * this.dpr;
    this.canvas.height = this.height * this.dpr;
    
    // Scale context to match device pixel ratio
    this.ctx.scale(this.dpr, this.dpr);
    

  }

  setupNodes() {
    // Calculate node count based on container area
    const area = this.width * this.height;
    const nodeCount = Math.floor(area * this.DENSITY);
    


    // Initialize nodes array (pooled for performance)
    this.nodes = [];
    for (let i = 0; i < nodeCount; i++) {
      this.nodes.push({
        x: Math.random() * this.width,
        y: Math.random() * this.height,
        vx: (Math.random() - 0.5) * this.NODE_SPEED,
        vy: (Math.random() - 0.5) * this.NODE_SPEED,
        originalVx: (Math.random() - 0.5) * this.NODE_SPEED,
        originalVy: (Math.random() - 0.5) * this.NODE_SPEED
      });
    }

    // Mouse tracking
    this.mouse = { x: -1000, y: -1000 };
  }

  setupIntersectionObserver() {
    // Pause animation when section is out of view
    this.observer = new IntersectionObserver((entries) => {
      const [entry] = entries;
      this.isVisible = entry.isIntersecting;
      
      if (this.isVisible && !this.animationRunning) {
        this.startAnimation();
      }
    }, { threshold: 0.1 });

    this.observer.observe(this.element);
  }

  setupEventListeners() {
    // Mouse tracking for subtle influence
    this.mouseMoveHandler = (e) => {
      const rect = this.element.getBoundingClientRect();
      this.mouse.x = e.clientX - rect.left;
      this.mouse.y = e.clientY - rect.top;
    };

    this.mouseLeaveHandler = () => {
      this.mouse.x = -1000;
      this.mouse.y = -1000;
    };

    // Resize handler
    this.resizeHandler = () => {
      this.resizeCanvas();
      this.setupNodes(); // Rebuild nodes for new area
    };

    this.element.addEventListener('mousemove', this.mouseMoveHandler);
    this.element.addEventListener('mouseleave', this.mouseLeaveHandler);
    window.addEventListener('resize', this.resizeHandler);
  }

  startAnimation() {
    if (this.animationRunning) return;
    
    this.animationRunning = true;
    this.animate();
  }

  animate() {
    if (!this.animationRunning || !this.isVisible) return;

    this.updateNodes();
    this.render();
    
    this.rafId = requestAnimationFrame(() => this.animate());
  }

  updateNodes() {
    this.nodes.forEach(node => {
      // Apply mouse influence (subtle attraction/repulsion)
      const dx = this.mouse.x - node.x;
      const dy = this.mouse.y - node.y;
      const distance = Math.sqrt(dx * dx + dy * dy);

      if (distance < this.MOUSE_INFLUENCE && distance > 0) {
        const force = (this.MOUSE_INFLUENCE - distance) / this.MOUSE_INFLUENCE;
        const angle = Math.atan2(dy, dx);
        
        // Gentle attraction towards mouse
        node.vx = node.originalVx + Math.cos(angle) * force * this.MOUSE_FORCE;
        node.vy = node.originalVy + Math.sin(angle) * force * this.MOUSE_FORCE;
      } else {
        // Return to original drift velocity
        node.vx += (node.originalVx - node.vx) * 0.02;
        node.vy += (node.originalVy - node.vy) * 0.02;
      }

      // Update position
      node.x += node.vx;
      node.y += node.vy;

      // Wrap around edges
      if (node.x < 0) node.x = this.width;
      if (node.x > this.width) node.x = 0;
      if (node.y < 0) node.y = this.height;
      if (node.y > this.height) node.y = 0;
    });
  }

  render() {
    // Clear canvas
    this.ctx.clearRect(0, 0, this.width, this.height);

    // Draw connections first (behind nodes)
    this.drawConnections();
    
    // Draw nodes on top
    this.drawNodes();
  }

  drawConnections() {
    for (let i = 0; i < this.nodes.length; i++) {
      for (let j = i + 1; j < this.nodes.length; j++) {
        const nodeA = this.nodes[i];
        const nodeB = this.nodes[j];
        
        const dx = nodeA.x - nodeB.x;
        const dy = nodeA.y - nodeB.y;
        const distance = Math.sqrt(dx * dx + dy * dy);

        if (distance < this.MAX_DISTANCE) {
          // Fade line opacity with distance
          const opacity = (1 - distance / this.MAX_DISTANCE) * 0.4;
          
          this.ctx.beginPath();
          this.ctx.moveTo(nodeA.x, nodeA.y);
          this.ctx.lineTo(nodeB.x, nodeB.y);
          this.ctx.strokeStyle = `rgba(100, 255, 255, ${opacity})`; // Brighter cyan
          this.ctx.lineWidth = 1.2;
          this.ctx.stroke();
        }
      }
    }
  }

  drawNodes() {
    this.nodes.forEach(node => {
      // Draw node with soft glow
      this.ctx.beginPath();
      this.ctx.arc(node.x, node.y, this.NODE_RADIUS, 0, Math.PI * 2);
      
      // Create radial gradient for glow effect
      const gradient = this.ctx.createRadialGradient(
        node.x, node.y, 0,
        node.x, node.y, this.NODE_RADIUS * 3
      );
      gradient.addColorStop(0, 'rgba(180, 140, 255, 1.0)'); // Bright violet center
      gradient.addColorStop(1, 'rgba(180, 140, 255, 0.2)'); // Visible glow
      
      this.ctx.fillStyle = gradient;
      this.ctx.fill();
    });
  }

  cleanup() {
    // Cancel animation frame
    if (this.rafId) {
      cancelAnimationFrame(this.rafId);
      this.rafId = null;
    }

    // Stop animation
    this.animationRunning = false;
    this.isVisible = false;

    // Remove event listeners
    if (this.mouseMoveHandler) {
      this.element.removeEventListener('mousemove', this.mouseMoveHandler);
      this.element.removeEventListener('mouseleave', this.mouseLeaveHandler);
      window.removeEventListener('resize', this.resizeHandler);
    }

    // Disconnect intersection observer
    if (this.observer) {
      this.observer.disconnect();
      this.observer = null;
    }

    // Clean up canvas
    if (this.canvas) {
      this.canvas.remove();
      this.canvas = null;
      this.ctx = null;
    }

    // Clear arrays
    this.nodes = null;
    this.mouse = null;
  }
}
