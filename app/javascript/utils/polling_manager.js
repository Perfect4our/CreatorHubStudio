/**
 * PollingManager - Unified HTTP polling system
 * Replaces ActionCable for non-real-time data updates
 * Handles tab visibility, error recovery, and performance optimization
 */
class PollingManager {
  constructor() {
    this.intervals = new Map();
    this.isVisible = !document.hidden;
    this.setupVisibilityHandling();
    this.setupErrorRecovery();
  }

  /**
   * Add a polling interval for a specific data type
   * @param {string} key - Unique identifier for this polling operation
   * @param {Function} callback - Function to execute on each poll
   * @param {number} delay - Polling interval in milliseconds
   * @param {Object} options - Additional options
   */
  addInterval(key, callback, delay, options = {}) {
    const {
      immediate = true,
      onlyWhenVisible = true,
      maxRetries = 3,
      backoffMultiplier = 2
    } = options;

    // Clear existing interval if any
    this.clearInterval(key);

    const intervalData = {
      callback,
      delay,
      onlyWhenVisible,
      maxRetries,
      backoffMultiplier,
      currentDelay: delay,
      retryCount: 0,
      isActive: true
    };

    this.intervals.set(key, intervalData);

    // Execute immediately if requested
    if (immediate && (!onlyWhenVisible || this.isVisible)) {
      this.executeCallback(key);
    }

    // Start the interval
    this.startInterval(key);
  }

  /**
   * Clear a specific polling interval
   * @param {string} key - Identifier of the interval to clear
   */
  clearInterval(key) {
    const intervalData = this.intervals.get(key);
    if (intervalData && intervalData.interval) {
      clearInterval(intervalData.interval);
      intervalData.isActive = false;
    }
    this.intervals.delete(key);
  }

  /**
   * Clear all polling intervals
   */
  clearAll() {
    this.intervals.forEach((_, key) => this.clearInterval(key));
  }

  /**
   * Pause all intervals (used when tab becomes hidden)
   */
  pauseAll() {
    this.intervals.forEach((intervalData, key) => {
      if (intervalData.interval) {
        clearInterval(intervalData.interval);
        intervalData.interval = null;
      }
    });
  }

  /**
   * Resume all intervals (used when tab becomes visible)
   */
  resumeAll() {
    this.intervals.forEach((intervalData, key) => {
      if (intervalData.isActive && !intervalData.interval) {
        this.startInterval(key);
      }
    });
  }

  /**
   * Start an interval for a specific key
   * @param {string} key - Interval identifier
   */
  startInterval(key) {
    const intervalData = this.intervals.get(key);
    if (!intervalData || intervalData.interval) return;

    intervalData.interval = setInterval(() => {
      if (!intervalData.onlyWhenVisible || this.isVisible) {
        this.executeCallback(key);
      }
    }, intervalData.currentDelay);
  }

  /**
   * Execute callback with error handling and retry logic
   * @param {string} key - Interval identifier
   */
  async executeCallback(key) {
    const intervalData = this.intervals.get(key);
    if (!intervalData) return;

    try {
      await intervalData.callback();
      
      // Reset retry count and delay on success
      intervalData.retryCount = 0;
      intervalData.currentDelay = intervalData.delay;
      
    } catch (error) {
      console.error(`[PollingManager] Error in ${key}:`, error);
      
      intervalData.retryCount++;
      
      if (intervalData.retryCount <= intervalData.maxRetries) {
        // Exponential backoff
        intervalData.currentDelay = Math.min(
          intervalData.delay * Math.pow(intervalData.backoffMultiplier, intervalData.retryCount),
          60000 // Max 1 minute delay
        );
        
        console.warn(`[PollingManager] Retrying ${key} in ${intervalData.currentDelay}ms (attempt ${intervalData.retryCount}/${intervalData.maxRetries})`);
        
        // Restart interval with new delay
        if (intervalData.interval) {
          clearInterval(intervalData.interval);
          this.startInterval(key);
        }
      } else {
        console.error(`[PollingManager] Max retries exceeded for ${key}, stopping polling`);
        this.clearInterval(key);
        
        // Emit custom event for error handling
        window.dispatchEvent(new CustomEvent('polling:max-retries-exceeded', {
          detail: { key, error }
        }));
      }
    }
  }

  /**
   * Setup tab visibility change handling
   */
  setupVisibilityHandling() {
    const handleVisibilityChange = () => {
      const wasVisible = this.isVisible;
      this.isVisible = !document.hidden;
      
      if (wasVisible && !this.isVisible) {
        // Tab became hidden
        console.log('[PollingManager] Tab hidden, pausing polling');
        this.pauseAll();
      } else if (!wasVisible && this.isVisible) {
        // Tab became visible
        console.log('[PollingManager] Tab visible, resuming polling');
        this.resumeAll();
        
        // Trigger immediate refresh when tab becomes visible
        this.intervals.forEach((_, key) => {
          this.executeCallback(key);
        });
      }
    };

    document.addEventListener('visibilitychange', handleVisibilityChange);
    
    // Also handle window focus/blur as backup
    window.addEventListener('focus', () => {
      if (this.isVisible) {
        this.intervals.forEach((_, key) => {
          this.executeCallback(key);
        });
      }
    });
  }

  /**
   * Setup global error recovery mechanisms
   */
  setupErrorRecovery() {
    // Handle network connectivity changes
    window.addEventListener('online', () => {
      console.log('[PollingManager] Network back online, resuming polling');
      this.intervals.forEach((intervalData, key) => {
        intervalData.retryCount = 0;
        intervalData.currentDelay = intervalData.delay;
        if (intervalData.isActive) {
          this.executeCallback(key);
        }
      });
    });

    window.addEventListener('offline', () => {
      console.log('[PollingManager] Network offline, polling will retry when back online');
    });
  }

  /**
   * Get status of all polling intervals
   * @returns {Object} Status information
   */
  getStatus() {
    const status = {};
    this.intervals.forEach((intervalData, key) => {
      status[key] = {
        isActive: intervalData.isActive,
        currentDelay: intervalData.currentDelay,
        retryCount: intervalData.retryCount,
        hasInterval: !!intervalData.interval
      };
    });
    return status;
  }
}

// Create global instance
export const pollingManager = new PollingManager();

// Cleanup on page unload
window.addEventListener('beforeunload', () => {
  pollingManager.clearAll();
});

export default pollingManager;
