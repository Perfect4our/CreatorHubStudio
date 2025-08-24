import { Controller } from "@hotwired/stimulus"
import RealtimeLoadingManager from "utils/realtime_loading_manager"
import dataSyncManager from "channels/data_sync_channel"

// Real-time Top Videos controller - handles video list updates
export default class extends Controller {
  static targets = ["container", "videosList", "statusIndicator", "emptyState"]
  static values = { 
    userId: Number,
    theme: String
  }

  connect() {
    console.log('[RealtimeVideos] 🎬 Controller connected for user:', this.userIdValue)
    
    this.loadingManager = null
    this.hasVideos = false
    this.refreshInProgress = false
    this.lastUpdateTime = 0  // Allow immediate refresh on initial load
    
    this.initializeLoadingManager()
    this.setupActionCable()
    
    // Listen for theme changes
    this.handleThemeChange = this.handleThemeChange.bind(this)
    document.addEventListener('theme:changed', this.handleThemeChange)
  }

  disconnect() {
    console.log('[RealtimeVideos] 🎬 Controller disconnecting')
    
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
      loadingText: 'Loading videos...',
      position: 'absolute',
      borderRadius: '12px'  // Match views chart styling
    })
  }

  setupActionCable() {
    // Handle multiple event types
    this.dataSyncCleanup = dataSyncManager.addHandler('videos_data_status', (data) => {
      this.handleVideosDataStatus(data)
    })

    dataSyncManager.addHandler('video_fetch_completed', (data) => {
      this.handleVideoFetchCompleted(data)
    })

    dataSyncManager.addHandler('dashboard_loading', (data) => {
      this.handleDashboardLoading(data)
    })

    dataSyncManager.addHandler('job_completion', (data) => {
      if (data.job_type === 'fetch_youtube_videos') {
        this.handleVideoJobCompletion(data)
      }
    })

    // Request initial status
    setTimeout(() => {
      dataSyncManager.requestStatus()
    }, 500)
  }

  handleDashboardLoading(data) {
    if (data.loading_states && data.loading_states.videos) {
      console.log('[RealtimeVideos] 🔄 Dashboard loading - showing videos loading state')
      this.loadingManager.show('Syncing videos...')
    }
  }

  handleVideosDataStatus(data) {
    console.log('[RealtimeVideos] 📊 Videos data status:', data)
    
    this.hasVideos = data.ready && data.videos_count > 0
    
    if (data.ready) {
      if (this.hasVideos) {
        this.loadingManager.hide()
        this.updateStatusIndicator(data.videos_count)
        
        // If we don't have content yet, refresh it
        if (!this.videosListTarget.innerHTML.trim()) {
          this.refreshVideosList()
        }
      } else {
        this.loadingManager.hide()
        this.showEmptyState()
      }
    } else {
      this.loadingManager.show('Loading videos...')
    }
  }

  handleVideoFetchCompleted(data) {
    console.log('[RealtimeVideos] ✅ Video fetch completed:', data)
    
    if (data.status === 'success') {
      // Small delay to ensure data is fully processed
      setTimeout(() => {
        this.refreshVideosList()
      }, 1000)
    }
  }

  handleVideoJobCompletion(data) {
    console.log('[RealtimeVideos] 🎯 Video job completion:', data)
    
    if (data.status === 'success') {
      this.refreshVideosList()
    }
  }

  async refreshVideosList() {
    if (this.refreshInProgress) {
      console.log('[RealtimeVideos] ⏳ Refresh already in progress, skipping')
      return
    }
    
    this.refreshInProgress = true
    
    try {
      // Production safeguard: timeout the request after 10 seconds
      const timeoutId = setTimeout(() => {
        console.error('[RealtimeVideos] ❌ Request timeout after 10 seconds')
        this.loadingManager.hide()
        this.showEmptyState()
        this.refreshInProgress = false
      }, 10000)
      console.log('[RealtimeVideos] 🔄 Refreshing videos list')
      
      // Show subtle loading state
      this.loadingManager.show('Updating videos...')
      
      // Fetch updated video list HTML
      const response = await fetch(`/api/v1/dashboard/top_videos`, {
        headers: { 
          'Accept': 'text/html',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })
      
      if (response.ok) {
        const html = await response.text()
        clearTimeout(timeoutId) // Clear timeout on successful response
        
        if (html.trim()) {
          this.videosListTarget.innerHTML = html
          this.hasVideos = true
          this.hideEmptyState()
          
          // Hide loading and add update pulse effect
          this.loadingManager.hide()
          this.loadingManager.pulseUpdate()
          
          console.log('[RealtimeVideos] ✅ Videos list updated successfully')
        } else {
          this.loadingManager.hide()
          this.showEmptyState()
        }
      } else {
        clearTimeout(timeoutId)
        console.error('[RealtimeVideos] ❌ Failed to fetch videos:', response.status)
        // Graceful degradation - don't show error state for non-critical failures
        if (response.status >= 500) {
          this.showEmptyState()
        } else {
          console.log('[RealtimeVideos] ⚠️ Non-critical error, keeping current state')
        }
      }
      
      this.loadingManager.hide()
      
    } catch (error) {
      clearTimeout(timeoutId)
      console.error('[RealtimeVideos] ❌ Error refreshing videos:', error)
      this.loadingManager.hide()
      // Only show empty state for network errors, not for other JS errors
      if (error.name === 'TypeError' && error.message.includes('fetch')) {
        this.showEmptyState()
      }
    } finally {
      this.refreshInProgress = false
    }
  }

  updateStatusIndicator(videosCount) {
    if (this.hasStatusIndicatorTarget) {
      const badge = this.statusIndicatorTarget.querySelector('.badge')
      if (badge) {
        badge.innerHTML = `<i class="fas fa-video"></i> ${videosCount}`
        badge.className = 'badge bg-success'
        badge.title = `${videosCount} videos loaded`
      }
    }
  }

  showEmptyState() {
    if (this.hasEmptyStateTarget) {
      this.emptyStateTarget.classList.remove('d-none')
    }
    
    if (this.hasVideosListTarget) {
      this.videosListTarget.innerHTML = ''
    }
    
    this.updateStatusIndicator(0)
  }

  hideEmptyState() {
    if (this.hasEmptyStateTarget) {
      this.emptyStateTarget.classList.add('d-none')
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
    console.log('[RealtimeVideos] 🔄 Manual refresh triggered')
    this.refreshVideosList()
  }
}
