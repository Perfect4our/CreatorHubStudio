/**
 * Unified Real-Time Loading Manager
 * Provides consistent loading animations across all dashboard components
 */

export class RealtimeLoadingManager {
  constructor(container, options = {}) {
    this.container = typeof container === 'string' ? document.querySelector(container) : container;
    this.options = {
      theme: 'light', // 'light' or 'dark'
      size: 'normal', // 'small', 'normal', 'large'
      showText: false,
      loadingText: 'Loading...',
      position: 'absolute', // 'absolute' or 'relative'
      borderRadius: '8px', // border radius for the overlay
      ...options
    };
    
    this.isLoading = false;
    this.overlay = null;
    
    this.init();
  }

  init() {
    if (!this.container) {
      console.warn('[RealtimeLoadingManager] Container not found');
      return;
    }

    // Ensure container has relative positioning for absolute overlays
    if (this.options.position === 'absolute') {
      const position = window.getComputedStyle(this.container).position;
      if (position === 'static') {
        this.container.style.position = 'relative';
      }
    }

    this.createOverlay();
  }

  createOverlay() {
    // Remove existing overlay if present
    if (this.overlay) {
      this.overlay.remove();
    }

    this.overlay = document.createElement('div');
    this.overlay.className = `realtime-loading-overlay ${this.options.theme} hidden`;
    
    // Create spinner
    const spinner = document.createElement('div');
    spinner.className = `realtime-spinner ${this.options.theme} ${this.options.size}`;
    
    // Create container for spinner and text
    const loadingContent = document.createElement('div');
    loadingContent.style.display = 'flex';
    loadingContent.style.flexDirection = 'column';
    loadingContent.style.alignItems = 'center';
    
    loadingContent.appendChild(spinner);
    
    // Add loading text if enabled
    if (this.options.showText) {
      const text = document.createElement('div');
      text.className = `realtime-loading-text ${this.options.theme}`;
      text.textContent = this.options.loadingText;
      loadingContent.appendChild(text);
    }
    
    this.overlay.appendChild(loadingContent);
    this.container.appendChild(this.overlay);
  }

  show(text = null) {
    if (this.isLoading) return;
    
    this.isLoading = true;
    
    // Update loading text if provided
    if (text && this.options.showText) {
      const textElement = this.overlay.querySelector('.realtime-loading-text');
      if (textElement) {
        textElement.textContent = text;
      }
    }
    
    // Add loading class to content (optional fade effect)
    const content = this.container.querySelector('.realtime-content');
    if (content) {
      content.classList.add('loading');
    }
    
    // Show overlay with animation
    this.overlay.classList.remove('hidden');
    
    console.log(`[RealtimeLoadingManager] Loading started: ${text || this.options.loadingText}`);
  }

  hide() {
    if (!this.isLoading) return;
    
    this.isLoading = false;
    
    // Remove loading class from content
    const content = this.container.querySelector('.realtime-content');
    if (content) {
      content.classList.remove('loading');
    }
    
    // Hide overlay with animation
    this.overlay.classList.add('hidden');
    
    console.log('[RealtimeLoadingManager] Loading completed');
  }

  setTheme(theme) {
    if (this.options.theme === theme) return;
    
    // Update theme classes
    this.overlay.classList.remove(this.options.theme);
    this.overlay.classList.add(theme);
    
    const spinner = this.overlay.querySelector('.realtime-spinner');
    spinner.classList.remove(this.options.theme);
    spinner.classList.add(theme);
    
    const text = this.overlay.querySelector('.realtime-loading-text');
    if (text) {
      text.classList.remove(this.options.theme);
      text.classList.add(theme);
    }
    
    this.options.theme = theme;
  }

  setText(text) {
    if (!this.options.showText) return;
    
    const textElement = this.overlay.querySelector('.realtime-loading-text');
    if (textElement) {
      textElement.textContent = text;
    }
    this.options.loadingText = text;
  }

  // Add pulse effect to indicate content was updated
  pulseUpdate() {
    this.container.classList.add('realtime-updated');
    
    // Remove class after animation completes
    setTimeout(() => {
      this.container.classList.remove('realtime-updated');
    }, 600);
  }

  // Static method to auto-detect theme from DOM
  static getTheme() {
    // Check for theme controller or data attribute
    const themeController = document.querySelector('[data-controller*="theme"]');
    if (themeController) {
      const theme = themeController.dataset.themeValue || 
                   themeController.getAttribute('data-theme') ||
                   document.documentElement.getAttribute('data-theme');
      return theme === 'dark' ? 'dark' : 'light';
    }
    
    // Fallback to checking dashboard theme cookie or class
    const isDark = document.documentElement.classList.contains('dark') ||
                   document.documentElement.getAttribute('data-theme') === 'dark' ||
                   document.cookie.includes('theme=dark');
    
    return isDark ? 'dark' : 'light';
  }

  // Static factory method with auto theme detection
  static create(container, options = {}) {
    const autoTheme = RealtimeLoadingManager.getTheme();
    return new RealtimeLoadingManager(container, {
      theme: autoTheme,
      ...options
    });
  }

  // Destroy the loading manager
  destroy() {
    if (this.overlay) {
      this.overlay.remove();
      this.overlay = null;
    }
    this.isLoading = false;
  }
}

// Export as default for easy importing
export default RealtimeLoadingManager;
