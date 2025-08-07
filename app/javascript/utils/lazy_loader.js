// Lazy loading utility for performance optimization
class LazyLoader {
  constructor() {
    this.observers = new Map();
    this.loadedComponents = new Set();
  }

  // Lazy load heavy chart components
  lazyLoadChart(selector, loadFunction) {
    const elements = document.querySelectorAll(selector);
    
    if (!elements.length) return;

    const observer = new IntersectionObserver(
      (entries) => {
        entries.forEach(entry => {
          if (entry.isIntersecting && !this.loadedComponents.has(entry.target)) {
            this.loadedComponents.add(entry.target);
            
            // Show loading state
            this.showLoadingState(entry.target);
            
            // Load the component with a small delay to prevent blocking
            setTimeout(() => {
              loadFunction(entry.target);
              this.hideLoadingState(entry.target);
            }, 100);
            
            observer.unobserve(entry.target);
          }
        });
      },
      {
        rootMargin: '50px', // Start loading 50px before element is visible
        threshold: 0.1
      }
    );

    elements.forEach(element => observer.observe(element));
    this.observers.set(selector, observer);
  }

  // Lazy load heavy JavaScript modules
  async lazyLoadModule(modulePath, executeFunction) {
    try {
      const module = await import(modulePath);
      if (executeFunction) {
        executeFunction(module);
      }
      return module;
    } catch (error) {
      console.error(`Failed to load module ${modulePath}:`, error);
      return null;
    }
  }

  // Defer heavy operations until page is idle
  deferUntilIdle(callback, timeout = 5000) {
    if ('requestIdleCallback' in window) {
      requestIdleCallback(callback, { timeout });
    } else {
      // Fallback for browsers without requestIdleCallback
      setTimeout(callback, 1);
    }
  }

  // Show loading skeleton for charts
  showLoadingState(element) {
    const skeleton = document.createElement('div');
    skeleton.className = 'chart-loading-skeleton';
    skeleton.innerHTML = `
      <div class="skeleton-chart" style="
        background: linear-gradient(90deg, #f0f0f0 25%, #e0e0e0 50%, #f0f0f0 75%);
        background-size: 200% 100%;
        animation: loading 1.5s infinite;
        width: 100%;
        height: 200px;
        border-radius: 8px;
      "></div>
      <style>
        @keyframes loading {
          0% { background-position: 200% 0; }
          100% { background-position: -200% 0; }
        }
      </style>
    `;
    
    element.appendChild(skeleton);
  }

  hideLoadingState(element) {
    const skeleton = element.querySelector('.chart-loading-skeleton');
    if (skeleton) {
      skeleton.remove();
    }
  }

  // Preload critical resources
  preloadResource(url, type = 'script') {
    const link = document.createElement('link');
    link.rel = 'preload';
    link.href = url;
    link.as = type;
    document.head.appendChild(link);
  }

  // Clean up observers when page unloads
  cleanup() {
    this.observers.forEach(observer => observer.disconnect());
    this.observers.clear();
    this.loadedComponents.clear();
  }
}

// Initialize global lazy loader
window.lazyLoader = new LazyLoader();

// Auto-cleanup on page unload
window.addEventListener('beforeunload', () => {
  window.lazyLoader.cleanup();
});

// Export for module usage
export default LazyLoader;
