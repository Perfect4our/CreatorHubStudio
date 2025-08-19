import { Controller } from "@hotwired/stimulus"
import RealtimeLoadingManager from "utils/realtime_loading_manager"
import dataSyncManager from "channels/data_sync_channel"

// Real-time KPI controller - handles VIEWS, WATCH TIME, SUBSCRIBERS, EST. REVENUE cards
export default class extends Controller {
  static targets = ["views", "watchTime", "subscribers", "revenue"]
  static values = { 
    userId: Number,
    theme: String
  }

  connect() {
    console.log('[RealtimeKPI] 📊 Controller connected for user:', this.userIdValue)
    
    this.loadingManagers = {}
    this.initializeLoadingManagers()
    this.setupActionCable()
    
    // Listen for theme changes
    this.handleThemeChange = this.handleThemeChange.bind(this)
    document.addEventListener('theme:changed', this.handleThemeChange)
  }

  disconnect() {
    console.log('[RealtimeKPI] 📊 Controller disconnecting')
    
    // Cleanup loading managers
    Object.values(this.loadingManagers).forEach(manager => manager.destroy())
    
    // Remove event listeners
    document.removeEventListener('theme:changed', this.handleThemeChange)
    
    // Cleanup ActionCable if needed
    if (this.dataSyncCleanup) {
      this.dataSyncCleanup()
    }
  }

  initializeLoadingManagers() {
    const theme = this.themeValue || RealtimeLoadingManager.getTheme()
    
    // Create loading manager for each KPI card
    if (this.hasViewsTarget) {
      this.loadingManagers.views = new RealtimeLoadingManager(this.viewsTarget, {
        theme: theme,
        size: 'small',
        showText: false
      })
    }
    
    if (this.hasWatchTimeTarget) {
      this.loadingManagers.watchTime = new RealtimeLoadingManager(this.watchTimeTarget, {
        theme: theme,
        size: 'small',
        showText: false
      })
    }
    
    if (this.hasSubscribersTarget) {
      this.loadingManagers.subscribers = new RealtimeLoadingManager(this.subscribersTarget, {
        theme: theme,
        size: 'small',
        showText: false
      })
    }
    
    if (this.hasRevenueTarget) {
      this.loadingManagers.revenue = new RealtimeLoadingManager(this.revenueTarget, {
        theme: theme,
        size: 'small',
        showText: false
      })
    }
    
    console.log('[RealtimeKPI] 📊 Initialized loading managers for', Object.keys(this.loadingManagers).length, 'KPI cards')
  }

  setupActionCable() {
    if (!this.userIdValue) {
      console.warn('[RealtimeKPI] No userId provided, skipping ActionCable setup')
      return
    }

    try {
      console.log('[RealtimeKPI] 🔌 Setting up ActionCable for KPI updates...')
      dataSyncManager.subscribe(this.userIdValue)
      
      // Register callbacks for different data types
      dataSyncManager.onDataStatus('kpi_data_updated', this.handleKpiUpdate.bind(this))
      dataSyncManager.onDataStatus('analytics_job_completed', this.handleAnalyticsJobCompleted.bind(this))
      dataSyncManager.onDataStatus('live_subscriber_update', this.handleSubscriberUpdate.bind(this))
      dataSyncManager.onDataStatus('revenue_data_updated', this.handleRevenueUpdate.bind(this))
      
      console.log('[RealtimeKPI] ✅ ActionCable callbacks registered')
      
    } catch (error) {
      console.error('[RealtimeKPI] ActionCable setup failed:', error)
    }
  }

  // Handle KPI data updates from ActionCable
  handleKpiUpdate(data) {
    console.log('[RealtimeKPI] 📊 Received KPI update:', data)
    
    if (data.kpi_data) {
      this.updateKpiValues(data.kpi_data)
    } else {
      // If no direct data, fetch from API
      this.fetchLatestKpiData()
    }
  }

  // Handle analytics job completion
  handleAnalyticsJobCompleted(data) {
    console.log('[RealtimeKPI] 🔄 Analytics job completed:', data.job_type)
    
    if (data.status === 'success') {
      // Show loading and fetch updated data
      this.showAllLoading('Updating analytics...')
      
      setTimeout(() => {
        this.fetchLatestKpiData()
      }, 1000) // Small delay to ensure data is ready
    }
  }

  // Handle live subscriber updates
  handleSubscriberUpdate(data) {
    console.log('[RealtimeKPI] 👥 Received subscriber update:', data)
    
    if (data.subscriber_count && this.hasSubscribersTarget) {
      this.updateSubscriberCount(data.subscriber_count, data.change)
    }
  }

  // Handle revenue data updates
  handleRevenueUpdate(data) {
    console.log('[RealtimeKPI] 💰 Received revenue update:', data)
    
    if (data.revenue && this.hasRevenueTarget) {
      this.updateRevenue(data.revenue)
    }
  }

  // Fetch latest KPI data from API
  async fetchLatestKpiData() {
    try {
      console.log('[RealtimeKPI] 📡 Fetching latest KPI data...')
      
      const response = await fetch('/api/v1/dashboard/kpi_summary', {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.getAttribute('content')
        }
      })
      
      if (response.ok) {
        const data = await response.json()
        console.log('[RealtimeKPI] 📊 Received KPI data:', data)
        
        if (data.success && data.kpi) {
          this.updateKpiValues(data.kpi)
        }
      } else {
        throw new Error(`API request failed: ${response.status}`)
      }
    } catch (error) {
      console.error('[RealtimeKPI] Failed to fetch KPI data:', error)
      this.hideAllLoading()
    }
  }

  // Update KPI values with animation
  updateKpiValues(kpiData) {
    console.log('[RealtimeKPI] 🔄 Updating KPI values:', kpiData)
    
    // Update Views
    if (kpiData.views !== undefined && this.hasViewsTarget) {
      this.updateKpiCard('views', this.formatNumber(kpiData.views))
    }
    
    // Update Watch Time
    if (kpiData.watch_hours !== undefined && this.hasWatchTimeTarget) {
      this.updateKpiCard('watchTime', `${kpiData.watch_hours}h`)
    }
    
    // Update Subscribers
    if (kpiData.subs !== undefined && this.hasSubscribersTarget) {
      const prefix = kpiData.subs >= 0 ? '+' : ''
      this.updateKpiCard('subscribers', `${prefix}${this.formatNumber(kpiData.subs)}`)
    }
    
    // Update Revenue
    if (kpiData.revenue !== undefined && this.hasRevenueTarget) {
      this.updateKpiCard('revenue', `$${kpiData.revenue.toFixed(2)}`)
    }
    
    this.hideAllLoading()
  }

  // Update individual KPI card with animation
  updateKpiCard(type, value) {
    const target = this[`${type}Target`]
    if (!target) return
    
    // Find the value element within the card
    const valueElement = target.querySelector('.kpi-value, .h5, .kpi-number')
    if (!valueElement) {
      console.warn(`[RealtimeKPI] Value element not found in ${type} card`)
      return
    }
    
    // Hide loading for this specific card
    if (this.loadingManagers[type]) {
      this.loadingManagers[type].hide()
    }
    
    // Update value with pulse animation
    valueElement.textContent = value
    
    // Add pulse effect
    if (this.loadingManagers[type]) {
      this.loadingManagers[type].pulseUpdate()
    }
    
    console.log(`[RealtimeKPI] ✅ Updated ${type}:`, value)
  }

  // Update subscriber count with special handling
  updateSubscriberCount(count, change = null) {
    if (!this.hasSubscribersTarget) return
    
    const prefix = change !== null ? (change >= 0 ? '+' : '') : '+'
    const displayValue = change !== null ? `${prefix}${this.formatNumber(change)}` : `+${this.formatNumber(count)}`
    
    this.updateKpiCard('subscribers', displayValue)
  }

  // Update revenue with formatting
  updateRevenue(revenue) {
    if (!this.hasRevenueTarget) return
    
    const formattedRevenue = `$${parseFloat(revenue).toFixed(2)}`
    this.updateKpiCard('revenue', formattedRevenue)
  }

  // Show loading on all KPI cards
  showAllLoading(text = 'Updating...') {
    Object.values(this.loadingManagers).forEach(manager => {
      manager.show(text)
    })
  }

  // Hide loading on all KPI cards
  hideAllLoading() {
    Object.values(this.loadingManagers).forEach(manager => {
      manager.hide()
    })
  }

  // Handle theme changes
  handleThemeChange(event) {
    const newTheme = event.detail?.theme || RealtimeLoadingManager.getTheme()
    console.log('[RealtimeKPI] 🎨 Theme changed to:', newTheme)
    
    Object.values(this.loadingManagers).forEach(manager => {
      manager.setTheme(newTheme)
    })
  }

  // Format numbers with commas
  formatNumber(num) {
    return new Intl.NumberFormat().format(num)
  }

  // Public method to manually trigger update
  refreshKpiData() {
    console.log('[RealtimeKPI] 🔄 Manual refresh triggered')
    this.showAllLoading('Refreshing...')
    this.fetchLatestKpiData()
  }
}
