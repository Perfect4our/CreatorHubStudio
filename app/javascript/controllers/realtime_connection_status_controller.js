import { Controller } from "@hotwired/stimulus"
import RealtimeLoadingManager from "utils/realtime_loading_manager"
import dataSyncManager from "channels/data_sync_channel"

// Real-time Connection Status controller - handles platform connection status
export default class extends Controller {
  static targets = ["banner", "message", "actionButton", "progressBar"]
  static values = { 
    userId: Number,
    theme: String,
    platform: String
  }

  connect() {
    console.log('[RealtimeConnection] 🔌 Controller connected for user:', this.userIdValue)
    
    this.loadingManager = null
    this.currentStatus = 'unknown'
    this.hideTimeout = null
    
    this.initializeLoadingManager()
    this.setupActionCable()
    
    // Listen for theme changes
    this.handleThemeChange = this.handleThemeChange.bind(this)
    document.addEventListener('theme:changed', this.handleThemeChange)
  }

  disconnect() {
    console.log('[RealtimeConnection] 🔌 Controller disconnecting')
    
    if (this.loadingManager) {
      this.loadingManager.destroy()
    }
    
    if (this.hideTimeout) {
      clearTimeout(this.hideTimeout)
    }
    
    document.removeEventListener('theme:changed', this.handleThemeChange)
    
    if (this.dataSyncCleanup) {
      this.dataSyncCleanup()
    }
  }

  initializeLoadingManager() {
    const theme = this.themeValue || RealtimeLoadingManager.getTheme()
    
    if (this.hasBannerTarget) {
      this.loadingManager = new RealtimeLoadingManager(this.bannerTarget, {
        theme: theme,
        size: 'small',
        showText: false
      })
    }
    
    console.log('[RealtimeConnection] 🔌 Initialized loading manager')
  }

  setupActionCable() {
    if (!this.userIdValue) {
      console.warn('[RealtimeConnection] No userId provided, skipping ActionCable setup')
      return
    }

    try {
      console.log('[RealtimeConnection] 🔌 Setting up ActionCable for connection updates...')
      dataSyncManager.subscribe(this.userIdValue)
      
      // Register callbacks for connection events
      dataSyncManager.onDataStatus('platform_connected', this.handlePlatformConnected.bind(this))
      dataSyncManager.onDataStatus('platform_disconnected', this.handlePlatformDisconnected.bind(this))
      dataSyncManager.onDataStatus('platform_error', this.handlePlatformError.bind(this))
      dataSyncManager.onDataStatus('job_started', this.handleJobStarted.bind(this))
      dataSyncManager.onDataStatus('job_completed', this.handleJobCompleted.bind(this))
      dataSyncManager.onDataStatus('job_failed', this.handleJobFailed.bind(this))
      dataSyncManager.onDataStatus('token_expired', this.handleTokenExpired.bind(this))
      
      console.log('[RealtimeConnection] ✅ ActionCable callbacks registered')
      
    } catch (error) {
      console.error('[RealtimeConnection] ActionCable setup failed:', error)
    }
  }

  // Handle platform connection events
  handlePlatformConnected(data) {
    console.log('[RealtimeConnection] ✅ Platform connected:', data)
    
    const platform = data.platform || this.platformValue || 'Platform'
    const message = data.message || `✅ Connected ${platform}! Syncing data...`
    
    this.showStatus('success', message, {
      autoHide: true,
      hideAfter: 5000,
      showProgress: true
    })
  }

  handlePlatformDisconnected(data) {
    console.log('[RealtimeConnection] 🔌 Platform disconnected:', data)
    
    const platform = data.platform || this.platformValue || 'Platform'
    const message = data.message || `${platform} account disconnected.`
    
    this.showStatus('info', message, {
      autoHide: true,
      hideAfter: 3000
    })
  }

  handlePlatformError(data) {
    console.log('[RealtimeConnection] ❌ Platform error:', data)
    
    const message = data.message || 'Connection error occurred. Please try again.'
    
    this.showStatus('error', message, {
      autoHide: true,
      hideAfter: 8000,
      actionText: 'Retry',
      actionHandler: () => this.retryConnection()
    })
  }

  // Handle job status events
  handleJobStarted(data) {
    console.log('[RealtimeConnection] 🔄 Job started:', data.job_type)
    
    const jobMessages = {
      'fetch_youtube_analytics': 'Fetching YouTube analytics...',
      'fetch_youtube_videos': 'Loading YouTube videos...',
      'fetch_tiktok_data': 'Syncing TikTok data...',
      'refresh_tokens': 'Refreshing connection...',
      'generate_daily_tracking': 'Processing daily metrics...'
    }
    
    const message = jobMessages[data.job_type] || `Processing ${data.job_type}...`
    
    this.showStatus('loading', message, {
      showProgress: true,
      autoHide: false
    })
  }

  handleJobCompleted(data) {
    console.log('[RealtimeConnection] ✅ Job completed:', data.job_type)
    
    const jobMessages = {
      'fetch_youtube_analytics': 'YouTube analytics updated!',
      'fetch_youtube_videos': 'YouTube videos loaded!',
      'fetch_tiktok_data': 'TikTok data synced!',
      'refresh_tokens': 'Connection refreshed!',
      'generate_daily_tracking': 'Daily metrics processed!'
    }
    
    const message = jobMessages[data.job_type] || `${data.job_type} completed!`
    
    this.showStatus('success', message, {
      autoHide: true,
      hideAfter: 3000
    })
  }

  handleJobFailed(data) {
    console.log('[RealtimeConnection] ❌ Job failed:', data.job_type)
    
    const message = data.error || `Failed to complete ${data.job_type}`
    
    this.showStatus('error', message, {
      autoHide: true,
      hideAfter: 5000,
      actionText: 'Retry',
      actionHandler: () => this.retryJob(data.job_type)
    })
  }

  handleTokenExpired(data) {
    console.log('[RealtimeConnection] 🔑 Token expired:', data)
    
    const platform = data.platform || this.platformValue || 'Platform'
    const message = `${platform} connection expired. Please reconnect.`
    
    this.showStatus('warning', message, {
      autoHide: false,
      actionText: 'Reconnect',
      actionHandler: () => this.reconnectPlatform(data.platform)
    })
  }

  // Show status banner with various options
  showStatus(type, message, options = {}) {
    console.log(`[RealtimeConnection] 📢 Showing ${type} status:`, message)
    
    if (!this.hasBannerTarget) return
    
    const {
      autoHide = false,
      hideAfter = 5000,
      showProgress = false,
      actionText = null,
      actionHandler = null
    } = options
    
    this.currentStatus = type
    
    // Clear any existing hide timeout
    if (this.hideTimeout) {
      clearTimeout(this.hideTimeout)
      this.hideTimeout = null
    }
    
    // Update banner classes
    this.bannerTarget.className = `connection-banner realtime-content status-${type}`
    
    // Update message
    if (this.hasMessageTarget) {
      this.messageTarget.textContent = message
    }
    
    // Update action button
    this.updateActionButton(actionText, actionHandler)
    
    // Update progress bar
    this.updateProgressBar(showProgress)
    
    // Show banner
    this.bannerTarget.style.display = 'block'
    this.bannerTarget.classList.add('realtime-updated')
    
    // Handle loading state
    if (type === 'loading') {
      this.showLoading()
    } else {
      this.hideLoading()
    }
    
    // Auto-hide if requested
    if (autoHide) {
      this.hideTimeout = setTimeout(() => {
        this.hideBanner()
      }, hideAfter)
    }
    
    setTimeout(() => {
      this.bannerTarget.classList.remove('realtime-updated')
    }, 600)
  }

  // Update action button
  updateActionButton(text, handler) {
    if (!this.hasActionButtonTarget) return
    
    if (text && handler) {
      this.actionButtonTarget.textContent = text
      this.actionButtonTarget.style.display = 'inline-block'
      
      // Remove existing listeners
      this.actionButtonTarget.replaceWith(this.actionButtonTarget.cloneNode(true))
      this.actionButtonTarget = this.element.querySelector('[data-realtime-connection-status-target="actionButton"]')
      
      // Add new listener
      this.actionButtonTarget.addEventListener('click', handler)
    } else {
      this.actionButtonTarget.style.display = 'none'
    }
  }

  // Update progress bar
  updateProgressBar(show) {
    if (!this.hasProgressBarTarget) return
    
    if (show) {
      this.progressBarTarget.style.display = 'block'
      this.progressBarTarget.classList.add('progress-indeterminate')
    } else {
      this.progressBarTarget.style.display = 'none'
      this.progressBarTarget.classList.remove('progress-indeterminate')
    }
  }

  // Hide banner
  hideBanner() {
    console.log('[RealtimeConnection] 📴 Hiding status banner')
    
    if (this.hasBannerTarget) {
      this.bannerTarget.style.display = 'none'
    }
    
    this.hideLoading()
    this.currentStatus = 'hidden'
    
    if (this.hideTimeout) {
      clearTimeout(this.hideTimeout)
      this.hideTimeout = null
    }
  }

  // Action handlers
  retryConnection() {
    console.log('[RealtimeConnection] 🔄 Retrying connection...')
    this.showStatus('loading', 'Retrying connection...', { showProgress: true })
    
    // Trigger platform reconnection
    window.location.href = `/auth/${this.platformValue || 'youtube'}`
  }

  retryJob(jobType) {
    console.log('[RealtimeConnection] 🔄 Retrying job:', jobType)
    this.showStatus('loading', `Retrying ${jobType}...`, { showProgress: true })
    
    // You could implement job retry logic here
    // For now, just hide after a delay
    setTimeout(() => {
      this.hideBanner()
    }, 2000)
  }

  reconnectPlatform(platform) {
    console.log('[RealtimeConnection] 🔗 Reconnecting platform:', platform)
    window.location.href = `/auth/${platform || this.platformValue || 'youtube'}`
  }

  // Loading state management
  showLoading() {
    if (this.loadingManager) {
      this.loadingManager.show()
    }
  }

  hideLoading() {
    if (this.loadingManager) {
      this.loadingManager.hide()
    }
  }

  // Handle theme changes
  handleThemeChange(event) {
    const newTheme = event.detail?.theme || RealtimeLoadingManager.getTheme()
    console.log('[RealtimeConnection] 🎨 Theme changed to:', newTheme)
    
    if (this.loadingManager) {
      this.loadingManager.setTheme(newTheme)
    }
  }

  // Public methods
  showConnecting(platform) {
    const platformName = platform || this.platformValue || 'Platform'
    this.showStatus('loading', `Connecting to ${platformName}...`, { 
      showProgress: true,
      autoHide: false 
    })
  }

  showConnected(platform) {
    const platformName = platform || this.platformValue || 'Platform'
    this.showStatus('success', `✅ Connected to ${platformName}!`, {
      autoHide: true,
      hideAfter: 3000
    })
  }

  showError(message) {
    this.showStatus('error', message, {
      autoHide: true,
      hideAfter: 8000
    })
  }

  // Manual hide
  hide() {
    this.hideBanner()
  }
}
