import { Controller } from "@hotwired/stimulus"
import RealtimeLoadingManager from "utils/realtime_loading_manager"
import dataSyncManager from "channels/data_sync_channel"

// Real-time Live Subscriber Counter controller
export default class extends Controller {
  static targets = ["count", "change", "velocity", "lastUpdate"]
  static values = { 
    userId: Number,
    theme: String,
    initialCount: Number
  }

  connect() {
    console.log('[RealtimeSubscribers] 👥 Controller connected for user:', this.userIdValue)
    
    this.loadingManager = null
    this.currentCount = this.initialCountValue || 0
    this.updateInterval = null
    
    this.initializeLoadingManager()
    this.setupActionCable()
    this.startUpdateInterval()
    
    // Listen for theme changes
    this.handleThemeChange = this.handleThemeChange.bind(this)
    document.addEventListener('theme:changed', this.handleThemeChange)
  }

  disconnect() {
    console.log('[RealtimeSubscribers] 👥 Controller disconnecting')
    
    // Cleanup
    if (this.loadingManager) {
      this.loadingManager.destroy()
    }
    
    if (this.updateInterval) {
      clearInterval(this.updateInterval)
    }
    
    document.removeEventListener('theme:changed', this.handleThemeChange)
    
    if (this.dataSyncCleanup) {
      this.dataSyncCleanup()
    }
  }

  initializeLoadingManager() {
    const theme = this.themeValue || RealtimeLoadingManager.getTheme()
    
    this.loadingManager = new RealtimeLoadingManager(this.element, {
      theme: theme,
      size: 'small',
      showText: false
    })
    
    console.log('[RealtimeSubscribers] 👥 Initialized loading manager')
  }

  setupActionCable() {
    if (!this.userIdValue) {
      console.warn('[RealtimeSubscribers] No userId provided, skipping ActionCable setup')
      return
    }

    try {
      console.log('[RealtimeSubscribers] 🔌 Setting up ActionCable for subscriber updates...')
      dataSyncManager.subscribe(this.userIdValue)
      
      // Register callbacks for subscriber updates
      dataSyncManager.onDataStatus('live_subscriber_update', this.handleSubscriberUpdate.bind(this))
      dataSyncManager.onDataStatus('subscriber_fetch_completed', this.handleSubscriberFetchCompleted.bind(this))
      
      console.log('[RealtimeSubscribers] ✅ ActionCable callbacks registered')
      
      // Request initial subscriber data
      this.requestSubscriberUpdate()
      
    } catch (error) {
      console.error('[RealtimeSubscribers] ActionCable setup failed:', error)
    }
  }

  // Start periodic updates (every 30 seconds)
  startUpdateInterval() {
    this.updateInterval = setInterval(() => {
      this.requestSubscriberUpdate()
    }, 30000) // 30 seconds
    
    console.log('[RealtimeSubscribers] ⏰ Started periodic updates (30s interval)')
  }

  // Request subscriber update via ActionCable
  requestSubscriberUpdate() {
    console.log('[RealtimeSubscribers] 📡 Requesting subscriber update...')
    
    if (dataSyncManager.checkSubscriberData) {
      dataSyncManager.checkSubscriberData()
    }
  }

  // Handle live subscriber updates from ActionCable
  handleSubscriberUpdate(data) {
    console.log('[RealtimeSubscribers] 👥 Received subscriber update:', data)
    
    if (data.subscriber_data) {
      this.updateSubscriberData(data.subscriber_data)
    }
  }

  // Handle subscriber fetch job completion
  handleSubscriberFetchCompleted(data) {
    console.log('[RealtimeSubscribers] 🔄 Subscriber fetch completed:', data)
    
    if (data.status === 'success' && data.subscriber_data) {
      this.updateSubscriberData(data.subscriber_data)
    }
  }

  // Update subscriber data with animation
  updateSubscriberData(data) {
    console.log('[RealtimeSubscribers] 🔄 Updating subscriber data:', data)
    
    const {
      total_subscribers,
      daily_gain,
      daily_loss,
      hourly_velocity,
      last_update
    } = data
    
    // Update main count with animation
    if (total_subscribers !== undefined) {
      this.animateCountChange(this.currentCount, total_subscribers)
      this.currentCount = total_subscribers
    }
    
    // Update daily change
    if (daily_gain !== undefined || daily_loss !== undefined) {
      const netChange = (daily_gain || 0) - (daily_loss || 0)
      this.updateDailyChange(netChange, daily_gain, daily_loss)
    }
    
    // Update hourly velocity
    if (hourly_velocity !== undefined) {
      this.updateVelocity(hourly_velocity)
    }
    
    // Update last update time
    if (last_update) {
      this.updateLastUpdate(last_update)
    }
    
    this.hideLoading()
    this.addPulseEffect()
  }

  // Animate count change with smooth transition
  animateCountChange(fromCount, toCount) {
    if (!this.hasCountTarget || fromCount === toCount) return
    
    const duration = 1000 // 1 second
    const startTime = performance.now()
    const difference = toCount - fromCount
    
    const animate = (currentTime) => {
      const elapsed = currentTime - startTime
      const progress = Math.min(elapsed / duration, 1)
      
      // Easing function for smooth animation
      const easeOutQuart = 1 - Math.pow(1 - progress, 4)
      const currentCount = Math.round(fromCount + (difference * easeOutQuart))
      
      this.countTarget.textContent = this.formatNumber(currentCount)
      
      if (progress < 1) {
        requestAnimationFrame(animate)
      } else {
        // Ensure final value is exact
        this.countTarget.textContent = this.formatNumber(toCount)
      }
    }
    
    requestAnimationFrame(animate)
    
    console.log(`[RealtimeSubscribers] 📈 Animating count: ${fromCount} → ${toCount}`)
  }

  // Update daily change display
  updateDailyChange(netChange, dailyGain = 0, dailyLoss = 0) {
    if (!this.hasChangeTarget) return
    
    const changeElement = this.changeTarget
    
    // Format change text
    let changeText = ''
    let changeClass = ''
    
    if (netChange > 0) {
      changeText = `+${this.formatNumber(netChange)}`
      changeClass = 'change-positive'
    } else if (netChange < 0) {
      changeText = `${this.formatNumber(netChange)}` // Already has negative sign
      changeClass = 'change-negative'
    } else {
      changeText = '0'
      changeClass = 'change-neutral'
    }
    
    // Add detailed breakdown if available
    if (dailyGain > 0 || dailyLoss > 0) {
      changeText += ` (+${dailyGain}/-${dailyLoss})`
    }
    
    changeElement.textContent = changeText
    changeElement.className = `daily-change ${changeClass}`
    
    console.log(`[RealtimeSubscribers] 📊 Updated daily change: ${changeText}`)
  }

  // Update velocity (subscribers per hour)
  updateVelocity(velocity) {
    if (!this.hasVelocityTarget) return
    
    const velocityElement = this.velocityTarget
    
    if (velocity > 0) {
      velocityElement.textContent = `+${this.formatNumber(velocity)}/hr`
      velocityElement.className = 'velocity velocity-positive'
    } else if (velocity < 0) {
      velocityElement.textContent = `${this.formatNumber(velocity)}/hr`
      velocityElement.className = 'velocity velocity-negative'
    } else {
      velocityElement.textContent = '0/hr'
      velocityElement.className = 'velocity velocity-neutral'
    }
    
    console.log(`[RealtimeSubscribers] ⚡ Updated velocity: ${velocity}/hr`)
  }

  // Update last update timestamp
  updateLastUpdate(timestamp) {
    if (!this.hasLastUpdateTarget) return
    
    const lastUpdateElement = this.lastUpdateTarget
    const updateTime = new Date(timestamp)
    const now = new Date()
    
    const timeDiff = Math.floor((now - updateTime) / 1000) // seconds
    
    let timeText = ''
    if (timeDiff < 60) {
      timeText = `${timeDiff}s ago`
    } else if (timeDiff < 3600) {
      timeText = `${Math.floor(timeDiff / 60)}m ago`
    } else {
      timeText = updateTime.toLocaleTimeString()
    }
    
    lastUpdateElement.textContent = `Updated ${timeText}`
    lastUpdateElement.title = updateTime.toLocaleString()
    
    console.log(`[RealtimeSubscribers] 🕐 Updated timestamp: ${timeText}`)
  }

  // Show loading state
  showLoading() {
    if (this.loadingManager) {
      this.loadingManager.show('Updating...')
    }
  }

  // Hide loading state
  hideLoading() {
    if (this.loadingManager) {
      this.loadingManager.hide()
    }
  }

  // Add pulse effect
  addPulseEffect() {
    this.element.classList.add('realtime-updated')
    setTimeout(() => {
      this.element.classList.remove('realtime-updated')
    }, 600)
  }

  // Handle theme changes
  handleThemeChange(event) {
    const newTheme = event.detail?.theme || RealtimeLoadingManager.getTheme()
    console.log('[RealtimeSubscribers] 🎨 Theme changed to:', newTheme)
    
    if (this.loadingManager) {
      this.loadingManager.setTheme(newTheme)
    }
  }

  // Format numbers with commas
  formatNumber(num) {
    return new Intl.NumberFormat().format(num || 0)
  }

  // Public methods for manual control
  refreshSubscriberData() {
    console.log('[RealtimeSubscribers] 🔄 Manual refresh triggered')
    this.showLoading()
    this.requestSubscriberUpdate()
  }

  setCount(count) {
    this.animateCountChange(this.currentCount, count)
    this.currentCount = count
  }
}
