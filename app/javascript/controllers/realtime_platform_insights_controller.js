import { Controller } from "@hotwired/stimulus"
import RealtimeLoadingManager from "utils/realtime_loading_manager"
import dataSyncManager from "channels/data_sync_channel"

// Real-time Platform Insights controller - handles analytics insights updates
export default class extends Controller {
  static targets = ["container", "insightsContent"]
  static values = { 
    userId: Number,
    platform: String,
    theme: String
  }

  connect() {
    console.log('[RealtimePlatformInsights] 📊 Controller connected for user:', this.userIdValue, 'platform:', this.platformValue)
    
    this.loadingManager = null
    this.refreshInProgress = false
    this.lastUpdateTime = 0  // Allow immediate refresh on initial load
    
    this.initializeLoadingManager()
    this.setupActionCable()
    
    // Listen for theme changes
    this.handleThemeChange = this.handleThemeChange.bind(this)
    document.addEventListener('theme:changed', this.handleThemeChange)
  }

  disconnect() {
    console.log('[RealtimePlatformInsights] 📊 Controller disconnecting')
    
    if (this.loadingManager) {
      this.loadingManager.destroy()
    }
    
    document.removeEventListener('theme:changed', this.handleThemeChange)
    
    if (this.dataSyncCleanup) {
      this.dataSyncCleanup()
    }
  }

  initializeLoadingManager() {
    const theme = this.themeValue || RealtimeLoadingManager.getTheme()
    
    this.loadingManager = new RealtimeLoadingManager(this.containerTarget, {
      theme: theme,
      size: 'normal',
      showText: true,
      loadingText: 'Loading insights...',
      position: 'absolute',
      borderRadius: '12px'  // Match views chart styling
    })
  }

  setupActionCable() {
    // Handle multiple event types
    this.dataSyncCleanup = dataSyncManager.addHandler('analytics_job_completed', (data) => {
      this.handleAnalyticsCompleted(data)
    })

    dataSyncManager.addHandler('platform_insights_updated', (data) => {
      this.handleInsightsUpdated(data)
    })

    dataSyncManager.addHandler('dashboard_loading', (data) => {
      this.handleDashboardLoading(data)
    })

    dataSyncManager.addHandler('kpi_data_updated', (data) => {
      // KPI updates often come with fresh analytics data
      if (data.ready) {
        // Reset throttle for immediate update when data is ready
        this.lastUpdateTime = 0
        setTimeout(() => {
          this.refreshInsights()
        }, 2000)
      }
    })

    dataSyncManager.addHandler('job_completion', (data) => {
      if (data.job_type === 'fetch_youtube_analytics' && data.status === 'success') {
        this.handleAnalyticsJobCompletion(data)
      }
    })

    // Request initial status
    setTimeout(() => {
      dataSyncManager.requestStatus()
    }, 1000)
  }

  handleDashboardLoading(data) {
    if (data.loading_states && data.loading_states.insights) {
      console.log('[RealtimePlatformInsights] 🔄 Dashboard loading - showing insights loading state')
      this.loadingManager.show('Analyzing performance...')
    }
  }

  handleAnalyticsCompleted(data) {
    console.log('[RealtimePlatformInsights] 📈 Analytics completed:', data)
    
    if (data.status === 'success') {
      // Delay to ensure analytics data is fully processed
      setTimeout(() => {
        this.refreshInsights()
      }, 3000)
    }
  }

  handleAnalyticsJobCompletion(data) {
    console.log('[RealtimePlatformInsights] 🎯 Analytics job completion:', data)
    
    if (data.status === 'success') {
      this.refreshInsights()
    }
  }

  handleInsightsUpdated(data) {
    console.log('[RealtimePlatformInsights] 💡 Insights updated:', data)
    
    // Only refresh if this update is for our platform
    if (!this.platformValue || data.platform === this.platformValue || data.platform === 'all') {
      // Reset throttle for immediate update when ActionCable signals new data
      this.lastUpdateTime = 0
      this.refreshInsights()
    }
  }

  async refreshInsights() {
    // Throttle refresh requests (max once per 5 seconds)
    const now = Date.now()
    if (this.refreshInProgress || (now - this.lastUpdateTime) < 5000) {
      console.log('[RealtimePlatformInsights] ⏳ Throttling refresh request')
      return
    }
    
    this.refreshInProgress = true
    this.lastUpdateTime = now
    
    try {
      console.log('[RealtimePlatformInsights] 🔄 Refreshing platform insights')
      
      // Show subtle loading state
      this.loadingManager.show('Updating insights...')
      
      // Build API URL with platform parameter
      const platform = this.platformValue || 'all'
      const url = `/api/v1/dashboard/platform_insights?platform=${platform}`
      
      // Fetch updated insights HTML
      const response = await fetch(url, {
        headers: { 
          'Accept': 'text/html',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })
      
      if (response.ok) {
        const html = await response.text()
        
        if (html.trim()) {
          this.insightsContentTarget.innerHTML = html
          
          // Add update pulse effect
          this.loadingManager.pulseUpdate()
          
          console.log('[RealtimePlatformInsights] ✅ Insights updated successfully')
        } else {
          console.log('[RealtimePlatformInsights] ⚠️ Empty insights response')
        }
      } else {
        console.error('[RealtimePlatformInsights] ❌ Failed to fetch insights:', response.status)
      }
      
      this.loadingManager.hide()
      
    } catch (error) {
      console.error('[RealtimePlatformInsights] ❌ Error refreshing insights:', error)
      this.loadingManager.hide()
    } finally {
      this.refreshInProgress = false
    }
  }

  handleThemeChange(event) {
    const newTheme = event.detail.theme
    if (this.loadingManager) {
      this.loadingManager.setTheme(newTheme)
    }
    this.themeValue = newTheme
  }

  // Manual refresh action (for debugging or user-triggered refresh)
  refresh() {
    console.log('[RealtimePlatformInsights] 🔄 Manual refresh triggered')
    this.lastUpdateTime = 0 // Reset throttle
    this.refreshInsights()
  }

  // Update insights with real-time data
  updateInsightValue(selector, value, format = 'number') {
    const element = this.insightsContentTarget.querySelector(selector)
    if (element) {
      let formattedValue = value
      
      switch (format) {
        case 'number':
          formattedValue = Number(value).toLocaleString()
          break
        case 'percentage':
          formattedValue = `${value}%`
          break
        case 'currency':
          formattedValue = `$${Number(value).toFixed(2)}`
          break
        case 'time':
          formattedValue = `${value}h`
          break
      }
      
      element.textContent = formattedValue
      
      // Add brief highlight effect
      element.style.transition = 'color 0.3s ease'
      element.style.color = '#28a745'
      setTimeout(() => {
        element.style.color = ''
      }, 600)
    }
  }
}
