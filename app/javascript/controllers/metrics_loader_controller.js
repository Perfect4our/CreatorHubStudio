import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="metrics-loader"
export default class extends Controller {
  static targets = ["loadingState"]
  static values = { loading: Boolean, refreshInterval: Number }

  connect() {
    console.log("📊 Metrics Loader connected")
    console.log("📊 Initial loading state:", this.loadingValue)
    
    // Set default refresh interval if not provided
    if (!this.hasRefreshIntervalValue) {
      this.refreshIntervalValue = 1500 // 1.5 seconds for very fast job completion detection
    }

    // Initialize polling state
    this.pollingStartTime = null
    this.consecutiveErrors = 0

    // Start polling if loading OR if we should check for completion
    if (this.loadingValue) {
      console.log("⏳ Metrics are loading, starting auto-refresh...")
      this.startPolling()
    } else {
      // Even if not in loading state, check once to see if we should be polling
      console.log("📊 Not in loading state, but checking if polling is needed...")
      this.checkIfPollingShouldStart()
    }
  }

  async checkIfPollingShouldStart() {
    try {
      const response = await fetch('/dashboard/job_status')
      if (response.ok) {
        const data = await response.json()
        console.log("📊 Initial job status check:", data)
        
        // Start polling if jobs are running or data is incomplete
        if (!data.jobs_complete || !data.has_data) {
          console.log("📊 Jobs still running or data incomplete - starting polling")
          this.startPolling()
        } else {
          console.log("📊 Jobs complete and data available - no polling needed")
        }
      }
    } catch (error) {
      console.warn("📊 Failed to check initial job status:", error)
      // Don't start polling on error to avoid spam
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
    this.pollCount = 0
    
    this.pollingInterval = setInterval(() => {
      this.pollCount++
      this.checkForUpdates()
      
      // Emergency auto-refresh after 30 seconds of polling (20 polls at 1.5s each)
      if (this.pollCount >= 20) {
        console.log("⚠️ Emergency auto-refresh after 30 seconds of polling")
        this.stopPolling()
        this.refreshPage()
      }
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
      console.log(`🔍 Checking job status (poll #${this.pollCount})...`)
      
      const response = await fetch('/dashboard/job_status', {
        method: 'GET',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest',
          'Cache-Control': 'no-cache'
        }
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const data = await response.json()
      console.log("📊 Job status response:", data)

      // Reset error counter on successful response
      this.consecutiveErrors = 0

      // Update loading message with progress if available
      if (data.progress_percentage !== undefined && this.hasLoadingStateTarget) {
        this.updateLoadingProgress(data.progress_percentage)
      }

      if (data.jobs_complete && data.has_data) {
        console.log("✅ Jobs complete and data available!")
        this.completeLoading()
      } else if (data.needs_auth) {
        console.log("🔐 Authentication required")
        this.handleAuthRequired()
      } else {
        console.log(`⏳ Still processing... (${data.subscriptions_needing_jobs || 0} jobs remaining)`)
        
        // Adjust polling interval based on progress
        if (this.pollCount > 10) {
          this.adjustPollingInterval()
        }
      }
      
    } catch (error) {
      console.error("❌ Failed to check for metric updates:", error)
      this.consecutiveErrors++
      
      // Show error state if we've been trying for a while
      this.handlePollingError(error)
    }
  }

  adjustPollingInterval() {
    // Slow down polling after initial burst
    const currentInterval = this.refreshIntervalValue
    const newInterval = Math.min(currentInterval + 1000, 10000) // Max 10 seconds
    
    if (newInterval !== currentInterval) {
      console.log(`🔄 Adjusting polling interval from ${currentInterval}ms to ${newInterval}ms`)
      this.refreshIntervalValue = newInterval
      
      // Restart interval with new timing
      this.stopPolling()
      this.startPolling()
    }
  }

  updateLoadingProgress(percentage) {
    const loadingContent = this.loadingStateTarget?.querySelector('.dashboard-loading-content')
    if (loadingContent) {
      const progressText = loadingContent.querySelector('.progress-text')
      if (progressText) {
        progressText.textContent = `Processing your data... ${percentage}% complete`
      } else {
        // Add progress text if it doesn't exist
        const messageP = loadingContent.querySelector('p')
        if (messageP) {
          messageP.innerHTML = `Your YouTube data is being processed in the background. <br><span class="progress-text">Processing... ${percentage}% complete</span>`
        }
      }
    }
  }

  completeLoading() {
    console.log("📊 Loading complete - refreshing dashboard")
    this.stopPolling()
    
    // Smooth fade out of loading overlay
    if (this.hasLoadingStateTarget) {
      this.loadingStateTarget.style.transition = 'opacity 0.5s ease-out'
      this.loadingStateTarget.style.opacity = '0'
      
      setTimeout(() => {
        // Refresh the page to show new data
        window.location.reload()
      }, 500)
    } else {
      // Immediate refresh if no loading target
      window.location.reload()
    }
  }

  handleAuthRequired() {
    console.log("🔐 Authentication required - redirecting")
    this.stopPolling()
    window.location.href = '/auth/youtube?analytics=true'
  }

  hasDataBeenLoaded(kpis) {
    // Check if we have meaningful data (not all zeros)
    if (!kpis) return false
    
    const hasViews = kpis.views && kpis.views.value > 0
    const hasSubscribers = kpis.subscribers && Math.abs(kpis.subscribers.value) > 0
    const hasRevenue = kpis.revenue && kpis.revenue.value > 0
    
    // Consider data loaded if we have any meaningful metrics (including negative subscriber changes)
    // Also consider loaded if we have zero values but they're from actual API data (not missing data)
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
    // Stop polling after 3 minutes OR 5 consecutive errors (more aggressive)
    const pollingDuration = this.pollingStartTime ? Date.now() - this.pollingStartTime : 0
    const tooManyErrors = this.consecutiveErrors >= 5
    const tooLongRunning = pollingDuration > 180000 // 3 minutes
    
    if (tooManyErrors || tooLongRunning) {
      const reason = tooManyErrors ? `${this.consecutiveErrors} consecutive errors` : '3 minutes timeout'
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

  // Update dashboard content dynamically without full page refresh
  async updateDashboardContent(apiData) {
    try {
      console.log("🔄 Updating dashboard content dynamically...")
      
      // Update KPI cards if we have the data
      if (apiData.kpis) {
        this.updateKPICards(apiData.kpis)
      }
      
      // Fetch and update chart data
      await this.updateChartData()
      
      // Update any other dynamic content
      this.updateLastSyncTime()
      
      console.log("✅ Dashboard content updated successfully")
    } catch (error) {
      console.error("❌ Failed to update dashboard content:", error)
      // Fallback to page refresh if dynamic update fails
      this.refreshPage()
    }
  }
  
  updateKPICards(kpis) {
    console.log("📊 Updating KPI cards with:", kpis)
    
    // Update Views KPI
    if (kpis.views) {
      const viewsElement = document.querySelector('[data-kpi="views"] .kpi-value')
      const viewsChangeElement = document.querySelector('[data-kpi="views"] .kpi-change')
      if (viewsElement) {
        viewsElement.textContent = this.formatNumber(kpis.views.value || 0)
        if (viewsChangeElement && kpis.views.change !== undefined) {
          this.updateChangeIndicator(viewsChangeElement, kpis.views.change)
        }
      }
    }
    
    // Update Subscribers KPI
    if (kpis.subscribers) {
      const subsElement = document.querySelector('[data-kpi="subscribers"] .kpi-value')
      const subsChangeElement = document.querySelector('[data-kpi="subscribers"] .kpi-change')
      if (subsElement) {
        subsElement.textContent = this.formatNumber(kpis.subscribers.value || 0)
        if (subsChangeElement && kpis.subscribers.change !== undefined) {
          this.updateChangeIndicator(subsChangeElement, kpis.subscribers.change)
        }
      }
    }
    
    // Update Watch Time KPI
    if (kpis.watch_time) {
      const watchTimeElement = document.querySelector('[data-kpi="watch_time"] .kpi-value')
      const watchTimeChangeElement = document.querySelector('[data-kpi="watch_time"] .kpi-change')
      if (watchTimeElement) {
        const hours = Math.round(kpis.watch_time.value || 0)
        watchTimeElement.textContent = `${hours}h`
        if (watchTimeChangeElement && kpis.watch_time.change !== undefined) {
          this.updateChangeIndicator(watchTimeChangeElement, kpis.watch_time.change)
        }
      }
    }
    
    // Update Revenue KPI
    if (kpis.revenue) {
      const revenueElement = document.querySelector('[data-kpi="revenue"] .kpi-value')
      const revenueChangeElement = document.querySelector('[data-kpi="revenue"] .kpi-change')
      if (revenueElement) {
        revenueElement.textContent = `$${(kpis.revenue.value || 0).toFixed(2)}`
        if (revenueChangeElement && kpis.revenue.change !== undefined) {
          this.updateChangeIndicator(revenueChangeElement, kpis.revenue.change)
        }
      }
    }
  }
  
  updateChangeIndicator(element, change) {
    // Remove existing classes
    element.classList.remove('text-success', 'text-danger', 'text-muted')
    
    if (change > 0) {
      element.classList.add('text-success')
      element.innerHTML = `<i class="fas fa-arrow-up me-1"></i>+${change.toFixed(1)}%`
    } else if (change < 0) {
      element.classList.add('text-danger')
      element.innerHTML = `<i class="fas fa-arrow-down me-1"></i>${change.toFixed(1)}%`
    } else {
      element.classList.add('text-muted')
      element.innerHTML = `<i class="fas fa-minus me-1"></i>0%`
    }
  }
  
  async updateChartData() {
    try {
      console.log("📈 Fetching updated chart data...")
      
      // Get current URL parameters to maintain filters
      const urlParams = new URLSearchParams(window.location.search)
      const chartUrl = `/api/v1/youtube_daily_metrics?${urlParams.toString()}`
      
      const response = await fetch(chartUrl, {
        method: 'GET',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })
      
      if (response.ok) {
        const chartData = await response.json()
        console.log("📊 Chart data received:", chartData)
        
        // Trigger chart update via custom event
        if (chartData.success && chartData.metrics) {
          this.triggerChartUpdate(chartData.metrics)
        }
      }
    } catch (error) {
      console.error("❌ Failed to update chart data:", error)
    }
  }
  
  triggerChartUpdate(metrics) {
    // Dispatch custom event for chart controllers to listen to
    const event = new CustomEvent('dashboard:chart-update', {
      detail: { metrics: metrics },
      bubbles: true
    })
    document.dispatchEvent(event)
    console.log("📡 Chart update event dispatched")
  }
  
  updateLastSyncTime() {
    // Update "Last updated" timestamp if it exists
    const lastUpdatedElement = document.querySelector('.last-updated-time')
    if (lastUpdatedElement) {
      const now = new Date()
      lastUpdatedElement.textContent = `Last updated: ${now.toLocaleTimeString()}`
    }
  }
  
  formatNumber(num) {
    if (num >= 1000000) {
      return (num / 1000000).toFixed(1) + 'M'
    } else if (num >= 1000) {
      return (num / 1000).toFixed(1) + 'K'
    }
    return num.toString()
  }
  
  // Manual refresh triggered by user
  refresh() {
    console.log("🔄 Manual refresh triggered - restarting polling")
    this.consecutiveErrors = 0
    this.startPolling()
  }
}