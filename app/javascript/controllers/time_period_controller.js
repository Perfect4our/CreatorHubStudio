import { Controller } from "@hotwired/stimulus"

// Efficient AJAX-based time selector for dashboard
export default class extends Controller {
  static targets = ["dropdown", "button", "menu", "selectedText"]
  static values = { 
    currentPeriod: String,
    currentChannel: String,
    updateUrl: String
  }

  connect() {
    console.log('🕐 Time period controller connecting...', {
      period: this.currentPeriodValue,
      channel: this.currentChannelValue,
      hasMenuTarget: this.hasMenuTarget,
      hasButtonTarget: this.hasButtonTarget,
      hasSelectedTextTarget: this.hasSelectedTextTarget
    })
    
    this.setupDropdown()
    this.updateDisplay()
    
    // Set default values
    if (!this.updateUrlValue) {
      this.updateUrlValue = "/api/v1/dashboard/update_period"
    }
    
    console.log('✅ Time period controller connected successfully')
  }

  setupDropdown() {
    // Close dropdown when clicking outside
    document.addEventListener('click', this.handleOutsideClick.bind(this))
    
    // Setup dropdown menu links
    this.menuTarget.querySelectorAll('.dropdown-item').forEach(link => {
      link.addEventListener('click', this.handlePeriodClick.bind(this))
    })
  }

  toggleDropdown(event) {
    event.preventDefault()
    event.stopPropagation()
    
    const menu = this.menuTarget
    const isOpen = !menu.classList.contains('d-none')
    
    console.log('🕐 Toggle dropdown clicked', { isOpen, classes: menu.className })
    
    if (isOpen) {
      this.closeDropdown()
    } else {
      this.openDropdown()
    }
  }

  openDropdown() {
    console.log('🔓 Opening dropdown menu')
    this.menuTarget.classList.remove('d-none')
    this.menuTarget.style.display = 'block'  // Ensure it's visible
    this.buttonTarget.setAttribute('aria-expanded', 'true')
    
    // Add Bootstrap dropdown positioning
    this.menuTarget.classList.add('show')
    
    console.log('✅ Dropdown opened', { 
      classes: this.menuTarget.className,
      display: this.menuTarget.style.display 
    })
  }

  closeDropdown() {
    console.log('🔒 Closing dropdown menu')
    this.menuTarget.classList.add('d-none')
    this.menuTarget.classList.remove('show')
    this.menuTarget.style.display = 'none'
    this.buttonTarget.setAttribute('aria-expanded', 'false')
  }

  handleOutsideClick(event) {
    if (!this.element.contains(event.target)) {
      this.closeDropdown()
    }
  }

  async handlePeriodClick(event) {
    event.preventDefault()
    event.stopPropagation()
    
    const link = event.currentTarget
    const period = link.dataset.period
    
    if (!period || period === this.currentPeriodValue) {
      this.closeDropdown()
      return
    }
    
    console.log(`🕐 Period change: ${this.currentPeriodValue} → ${period}`)
    
    try {
      // Close dropdown immediately for better UX
      this.closeDropdown()
      
      // Show loading state
      this.showLoadingState(period)
      
      // Make AJAX call
      await this.updateDashboardPeriod(period)
      
    } catch (error) {
      console.error('❌ Failed to update period:', error)
      this.showErrorState('Failed to update time period. Please refresh the page.')
    }
  }

  async updateDashboardPeriod(period) {
    const startTime = performance.now()
    
    // Get current channel from URL or default to 'all'
    const urlParams = new URLSearchParams(window.location.search)
    const currentChannel = urlParams.get('channel') || this.currentChannelValue || 'all'
    
    const response = await fetch(this.updateUrlValue, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-CSRF-Token': document.querySelector('[name="csrf-token"]').content
      },
      body: JSON.stringify({
        period: period,
        channel: currentChannel
      })
    })
    
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}: ${response.statusText}`)
    }
    
    const data = await response.json()
    const endTime = performance.now()
    
    if (!data.success) {
      throw new Error(data.error || 'Unknown error occurred')
    }
    
    console.log(`✅ Period update completed in ${Math.round(endTime - startTime)}ms`, {
      period: data.period,
      cached: data.cached,
      fastFilter: data.data?.fast_filter
    })
    
    // Update the dashboard with new data
    this.updateDashboard(data.data, period)
  }

  updateDashboard(data, period) {
    // Update current period
    this.currentPeriodValue = period
    this.updateDisplay()
    
    // Update URL without page reload
    this.updateBrowserUrl(period)
    
    // Update KPI cards
    this.updateKPIs(data.kpis)
    
    // Update chart
    this.updateChart(data.chart_data, period)
    
    // Update platform breakdown
    this.updatePlatformBreakdown(data.platform_stats)
    
    // Show success feedback
    this.showSuccessState(data.cached, data.fast_filter)
  }

  updateKPIs(kpis) {
    console.log('📊 Updating KPIs with data:', kpis)
    
    // Update views
    const viewsElement = document.querySelector('[data-kpi="views"] .kpi-value')
    if (viewsElement && kpis.views !== undefined && kpis.views !== null) {
      const views = parseInt(kpis.views) || 0
      viewsElement.textContent = views.toLocaleString()
    }
    
    // Update watch time
    const watchTimeElement = document.querySelector('[data-kpi="watch_time"] .kpi-value')
    if (watchTimeElement && kpis.watch_hours !== undefined && kpis.watch_hours !== null) {
      const watchHours = parseFloat(kpis.watch_hours) || 0
      watchTimeElement.textContent = `${watchHours}h`
    }
    
    // Update subscribers
    const subsElement = document.querySelector('[data-kpi="subscribers"] .kpi-value')
    if (subsElement && kpis.subs !== undefined && kpis.subs !== null) {
      const subs = parseInt(kpis.subs) || 0
      const subsText = subs >= 0 ? `+${subs}` : subs.toString()
      subsElement.textContent = subsText
    }
    
    // Update revenue with proper type checking
    const revenueElement = document.querySelector('[data-kpi="revenue"] .kpi-value')
    if (revenueElement && kpis.revenue !== undefined && kpis.revenue !== null) {
      const revenue = parseFloat(kpis.revenue) || 0
      revenueElement.textContent = `$${revenue.toFixed(2)}`
    }
    
    console.log('✅ KPIs updated successfully')
  }

  updateChart(chartData, period) {
    // Find the chart controller and update it
    const chartElement = document.querySelector('[data-controller*="views-chart"]')
    if (!chartElement) {
      console.warn('⚠️ Chart element not found')
      return
    }
    
    const chartController = this.application.getControllerForElementAndIdentifier(chartElement, 'views-chart')
    if (chartController && chartController.updateChartData) {
      chartController.updateChartData(chartData, period)
      console.log('📈 Chart updated for period:', period)
    } else {
      console.warn('⚠️ Chart controller not found or missing updateChartData method')
    }
  }

  updatePlatformBreakdown(platformStats) {
    // Update platform breakdown views
    if (platformStats?.youtube?.views !== undefined) {
      const platformViewsElement = document.querySelector('[data-platform-stat="youtube-views"]')
      if (platformViewsElement) {
        platformViewsElement.textContent = platformStats.youtube.views.toLocaleString()
      }
    }
    
    console.log('🏢 Platform breakdown updated:', platformStats)
  }

  updateDisplay() {
    // Update the dropdown button text
    const periodText = this.getPeriodDisplayText(this.currentPeriodValue)
    if (this.hasSelectedTextTarget) {
      this.selectedTextTarget.textContent = periodText
    }
    
    // Update active states in dropdown
    this.menuTarget.querySelectorAll('.dropdown-item').forEach(link => {
      const period = link.dataset.period
      if (period === this.currentPeriodValue) {
        link.classList.add('active')
      } else {
        link.classList.remove('active')
      }
    })
  }

  updateBrowserUrl(period) {
    const url = new URL(window.location)
    url.searchParams.set('period', period)
    
    // Preserve current channel parameter
    const currentChannel = url.searchParams.get('channel')
    if (currentChannel) {
      url.searchParams.set('channel', currentChannel)
    }
    
    // Use replaceState to avoid adding to browser history
    window.history.replaceState({}, '', url.toString())
  }

  showLoadingState(period) {
    const periodText = this.getPeriodDisplayText(period)
    
    // Lock the dropdown to prevent multiple simultaneous requests
    this.buttonTarget.disabled = true
    this.buttonTarget.classList.add('loading')
    
    if (this.hasSelectedTextTarget) {
      this.selectedTextTarget.innerHTML = `<i class="fas fa-spinner fa-spin me-1"></i>${periodText}`
    }
    
    // Show loading overlay on entire dashboard
    this.showDashboardLoading()
    
    console.log('🔒 Time selector locked during API call')
  }

  showSuccessState(cached, fastFilter) {
    // Unlock the dropdown
    this.buttonTarget.disabled = false
    this.buttonTarget.classList.remove('loading')
    
    if (this.hasSelectedTextTarget) {
      // Remove any loading spinner
      const periodText = this.getPeriodDisplayText(this.currentPeriodValue)
      this.selectedTextTarget.textContent = periodText
    }
    
    // Hide loading overlay
    this.hideDashboardLoading()
    
    // Show brief success feedback
    if (fastFilter) {
      console.log('⚡ Fast filter applied - no API calls needed')
    } else if (cached) {
      console.log('💾 Used cached data - super fast response')
    } else {
      console.log('🔄 Fresh data loaded and cached')
    }
    
    console.log('🔓 Time selector unlocked')
  }

  showErrorState(message) {
    // Unlock the dropdown
    this.buttonTarget.disabled = false
    this.buttonTarget.classList.remove('loading')
    
    // Reset button text
    if (this.hasSelectedTextTarget) {
      const periodText = this.getPeriodDisplayText(this.currentPeriodValue)
      this.selectedTextTarget.textContent = periodText
    }
    
    // Hide loading overlay
    this.hideDashboardLoading()
    
    // Show error notification
    this.showErrorNotification(message)
    
    console.error('❌ Time period update failed:', message)
  }

  showDashboardLoading() {
    // Create or show loading overlay
    let overlay = document.getElementById('dashboard-loading-overlay')
    if (!overlay) {
      overlay = document.createElement('div')
      overlay.id = 'dashboard-loading-overlay'
      overlay.className = 'position-fixed top-0 start-0 w-100 h-100 d-flex justify-content-center align-items-center'
      overlay.style.cssText = `
        background: rgba(255, 255, 255, 0.8);
        z-index: 9999;
        backdrop-filter: blur(2px);
      `
      overlay.innerHTML = `
        <div class="text-center">
          <div class="spinner-border text-primary mb-2" role="status">
            <span class="visually-hidden">Loading...</span>
          </div>
          <div class="text-muted">Updating dashboard...</div>
        </div>
      `
      document.body.appendChild(overlay)
    } else {
      overlay.classList.remove('d-none')
    }
  }

  hideDashboardLoading() {
    const overlay = document.getElementById('dashboard-loading-overlay')
    if (overlay) {
      overlay.classList.add('d-none')
    }
  }

  showErrorNotification(message) {
    // Simple error notification
    const notification = document.createElement('div')
    notification.className = 'alert alert-danger position-fixed top-0 end-0 m-3'
    notification.style.cssText = 'z-index: 10000; max-width: 300px;'
    notification.innerHTML = `
      <strong>Error:</strong> ${message}
      <button type="button" class="btn-close" data-bs-dismiss="alert"></button>
    `
    document.body.appendChild(notification)
    
    // Auto-remove after 5 seconds
    setTimeout(() => {
      if (notification.parentNode) {
        notification.parentNode.removeChild(notification)
      }
    }, 5000)
  }

  getPeriodDisplayText(period) {
    switch (period) {
      case '7': return 'Last 7 Days'
      case '28': return 'Last 28 Days'
      case '90': return 'Last 90 Days'
      case '365': return 'Last 365 Days'
      case '2025': return 'Year 2025'
      case '2024': return 'Year 2024'
      default: return 'Last 28 Days'
    }
  }
}