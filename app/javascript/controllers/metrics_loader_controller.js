import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="metrics-loader"
export default class extends Controller {
  static targets = ["loadingState"]
  static values = { loading: Boolean, refreshInterval: Number }

  connect() {
    console.log("📊 Metrics Loader connected")
    
    // Set default refresh interval if not provided
    if (!this.hasRefreshIntervalValue) {
      this.refreshIntervalValue = 4000 // 4 seconds for balance between responsiveness and server load
    }

    // Initialize polling state
    this.pollingStartTime = null
    this.consecutiveErrors = 0

    // If we're in loading state, start polling for updates
    if (this.loadingValue) {
      console.log("⏳ Metrics are loading, starting auto-refresh...")
      this.startPolling()
    }
  }

  disconnect() {
    this.stopPolling()
  }

  loadingValueChanged() {
    if (this.loadingValue) {
      this.startPolling()
    } else {
      this.stopPolling()
      this.showMetrics()
    }
  }

  startPolling() {
    // Stop any existing polling
    this.stopPolling()
    
    console.log(`🔄 Starting metrics polling every ${this.refreshIntervalValue}ms`)
    
    // Track when polling started
    this.pollingStartTime = Date.now()
    this.consecutiveErrors = 0
    
    this.pollingInterval = setInterval(() => {
      this.checkForUpdates()
    }, this.refreshIntervalValue)
  }

  stopPolling() {
    if (this.pollingInterval) {
      console.log("⏹️ Stopping metrics polling")
      clearInterval(this.pollingInterval)
      this.pollingInterval = null
    }
  }

  async checkForUpdates() {
    try {
      console.log("🔍 Checking for metric updates...")
      
      // Get current URL parameters to maintain filters
      const urlParams = new URLSearchParams(window.location.search)
      const checkUrl = `/api/v1/analytics/kpi_summary?${urlParams.toString()}`
      
      const response = await fetch(checkUrl, {
        method: 'GET',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const data = await response.json()
      
      console.log("📊 Polling response:", {
        success: data.success,
        loading: data.loading,
        has_kpis: !!data.kpis,
        period: data.period,
        platform: data.platform
      })
      
      if (data.success && !data.loading) {
        console.log("✅ Jobs completed (loading: false), refreshing page...")
        this.consecutiveErrors = 0 // Reset error count on success
        this.refreshPage()
      } else if (data.loading) {
        console.log("⏳ Jobs still running (loading: true)...")
        this.consecutiveErrors = 0 // Reset error count on successful API call
      } else if (!data.success) {
        console.log("❌ API response not successful:", data)
        this.consecutiveErrors++
      } else {
        console.log("⏳ Data still loading (success but no loading field)...")
        this.consecutiveErrors = 0 // Reset error count on successful API call
      }
      
    } catch (error) {
      console.error("❌ Failed to check for metric updates:", error)
      this.consecutiveErrors++
      
      // Show error state if we've been trying for a while
      this.handlePollingError(error)
    }
  }

  hasDataBeenLoaded(kpis) {
    // Check if we have meaningful data (not all zeros)
    if (!kpis) return false
    
    const hasViews = kpis.views && kpis.views.value > 0
    const hasSubscribers = kpis.subscribers && Math.abs(kpis.subscribers.value) > 0
    const hasRevenue = kpis.revenue && kpis.revenue.value > 0
    
    // Consider data loaded if we have any meaningful metrics (including negative subscriber changes)
    return hasViews || hasSubscribers || hasRevenue
  }

  refreshPage() {
    // Preserve current URL parameters when refreshing
    window.location.reload()
  }

  showMetrics() {
    if (this.hasLoadingStateTarget) {
      this.loadingStateTarget.style.display = 'none'
      
      // Remove blur effect from main content
      const mainContent = document.querySelector('[data-metrics-loader-loading-value]')
      if (mainContent) {
        mainContent.setAttribute('data-metrics-loader-loading-value', 'false')
      }
    }
  }

  showLoading() {
    if (this.hasLoadingStateTarget) {
      this.loadingStateTarget.style.display = 'flex'
      
      // Add blur effect to main content
      const mainContent = document.querySelector('[data-metrics-loader-loading-value]')
      if (mainContent) {
        mainContent.setAttribute('data-metrics-loader-loading-value', 'true')
      }
    }
  }

  handlePollingError(error) {
    // Stop polling after 5 minutes OR 10 consecutive errors
    const pollingDuration = this.pollingStartTime ? Date.now() - this.pollingStartTime : 0
    const tooManyErrors = this.consecutiveErrors >= 10
    const tooLongRunning = pollingDuration > 300000 // 5 minutes
    
    if (tooManyErrors || tooLongRunning) {
      const reason = tooManyErrors ? `${this.consecutiveErrors} consecutive errors` : '5 minutes timeout'
      console.warn(`⚠️ Polling stopped due to ${reason}`)
      this.stopPolling()
      this.showErrorState(error, reason)
    }
  }

  showErrorState(error, reason = 'Unknown error') {
    if (this.hasLoadingStateTarget) {
      this.loadingStateTarget.innerHTML = `
        <div class="dashboard-loading-content">
          <div class="text-warning mb-4">
            <i class="fas fa-exclamation-triangle" style="font-size: 4rem;"></i>
          </div>
          <h3 class="text-white mb-3">Failed to load data</h3>
          <p class="text-white-50 mb-4">Polling stopped due to: ${reason}. Please try refreshing the page.</p>
          <button class="btn btn-outline-light btn-lg" onclick="window.location.reload()">
            <i class="fas fa-sync-alt me-2"></i> Refresh Page
          </button>
          <button class="btn btn-secondary btn-lg ms-2" onclick="this.closest('[data-controller*=metrics-loader]').querySelector('[data-action*=refresh]')?.click() || location.reload()">
            <i class="fas fa-redo me-2"></i> Retry Polling
          </button>
        </div>
      `
    }
  }

  // Manual refresh triggered by user
  refresh() {
    console.log("🔄 Manual refresh triggered - restarting polling")
    this.consecutiveErrors = 0
    this.startPolling()
  }
}