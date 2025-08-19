import { Controller } from "@hotwired/stimulus"
import RealtimeLoadingManager from "utils/realtime_loading_manager"
import dataSyncManager from "channels/data_sync_channel"

// Real-time Video List controller - handles video grid updates
export default class extends Controller {
  static targets = ["videoGrid", "videoCount", "emptyState"]
  static values = { 
    userId: Number,
    theme: String,
    platform: String
  }

  connect() {
    console.log('[RealtimeVideos] 🎬 Controller connected for user:', this.userIdValue)
    
    this.loadingManager = null
    this.initializeLoadingManager()
    this.setupActionCable()
    
    // Listen for theme changes
    this.handleThemeChange = this.handleThemeChange.bind(this)
    document.addEventListener('theme:changed', this.handleThemeChange)
  }

  disconnect() {
    console.log('[RealtimeVideos] 🎬 Controller disconnecting')
    
    // Cleanup loading manager
    if (this.loadingManager) {
      this.loadingManager.destroy()
    }
    
    // Remove event listeners
    document.removeEventListener('theme:changed', this.handleThemeChange)
    
    // Cleanup ActionCable if needed
    if (this.dataSyncCleanup) {
      this.dataSyncCleanup()
    }
  }

  initializeLoadingManager() {
    const theme = this.themeValue || RealtimeLoadingManager.getTheme()
    const container = this.hasVideoGridTarget ? this.videoGridTarget : this.element
    
    this.loadingManager = new RealtimeLoadingManager(container, {
      theme: theme,
      size: 'normal',
      showText: true,
      loadingText: 'Loading videos...'
    })
    
    console.log('[RealtimeVideos] 🎬 Initialized loading manager with theme:', theme)
  }

  setupActionCable() {
    if (!this.userIdValue) {
      console.warn('[RealtimeVideos] No userId provided, skipping ActionCable setup')
      return
    }

    try {
      console.log('[RealtimeVideos] 🔌 Setting up ActionCable for video updates...')
      dataSyncManager.subscribe(this.userIdValue)
      
      // Register callbacks for video-related updates
      dataSyncManager.onDataStatus('videos_data_status', this.handleVideoDataStatus.bind(this))
      dataSyncManager.onDataStatus('video_fetch_completed', this.handleVideoFetchCompleted.bind(this))
      dataSyncManager.onDataStatus('video_updated', this.handleVideoUpdated.bind(this))
      
      console.log('[RealtimeVideos] ✅ ActionCable callbacks registered')
      
    } catch (error) {
      console.error('[RealtimeVideos] ActionCable setup failed:', error)
    }
  }

  // Handle video data status updates
  handleVideoDataStatus(data) {
    console.log('[RealtimeVideos] 🎬 Received video data status:', data)
    
    if (data.ready && data.videos_count > 0) {
      console.log('[RealtimeVideos] ✅ Videos are ready, fetching latest data...')
      this.fetchLatestVideos()
    } else if (data.ready && data.videos_count === 0) {
      console.log('[RealtimeVideos] 📝 No videos available, showing empty state')
      this.showEmptyState()
    } else {
      console.log('[RealtimeVideos] ⏳ Videos not ready yet, showing loading...')
      this.showLoading('Fetching videos...')
    }
  }

  // Handle video fetch job completion
  handleVideoFetchCompleted(data) {
    console.log('[RealtimeVideos] 🔄 Video fetch completed:', data)
    
    if (data.status === 'success') {
      this.showLoading('Loading new videos...')
      
      // Small delay to ensure data is ready
      setTimeout(() => {
        this.fetchLatestVideos()
      }, 1500)
    } else {
      console.error('[RealtimeVideos] Video fetch failed:', data.error)
      this.hideLoading()
    }
  }

  // Handle individual video updates
  handleVideoUpdated(data) {
    console.log('[RealtimeVideos] 📹 Video updated:', data.video_id)
    
    if (data.video_data) {
      this.updateVideoInGrid(data.video_data)
    }
  }

  // Fetch latest videos from API
  async fetchLatestVideos() {
    try {
      console.log('[RealtimeVideos] 📡 Fetching latest videos...')
      
      const params = new URLSearchParams()
      if (this.platformValue) {
        params.append('platform', this.platformValue)
      }
      
      const response = await fetch(`/api/v1/videos?${params}`, {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.getAttribute('content')
        }
      })
      
      if (response.ok) {
        const data = await response.json()
        console.log('[RealtimeVideos] 🎬 Received videos data:', data)
        
        if (data.success && data.videos) {
          this.updateVideoGrid(data.videos)
        } else {
          this.showEmptyState()
        }
      } else {
        throw new Error(`API request failed: ${response.status}`)
      }
    } catch (error) {
      console.error('[RealtimeVideos] Failed to fetch videos:', error)
      this.hideLoading()
    }
  }

  // Update the entire video grid
  updateVideoGrid(videos) {
    console.log('[RealtimeVideos] 🔄 Updating video grid with', videos.length, 'videos')
    
    if (videos.length === 0) {
      this.showEmptyState()
      return
    }
    
    if (this.hasVideoGridTarget) {
      // Clear existing content
      this.videoGridTarget.innerHTML = ''
      
      // Add videos to grid
      videos.forEach(video => {
        const videoElement = this.createVideoElement(video)
        this.videoGridTarget.appendChild(videoElement)
      })
      
      // Update video count if target exists
      if (this.hasVideoCountTarget) {
        this.videoCountTarget.textContent = videos.length
      }
      
      // Hide empty state
      if (this.hasEmptyStateTarget) {
        this.emptyStateTarget.style.display = 'none'
      }
      
      // Show grid
      this.videoGridTarget.style.display = ''
    }
    
    this.hideLoading()
    this.addPulseEffect()
  }

  // Update or add individual video in grid
  updateVideoInGrid(videoData) {
    console.log('[RealtimeVideos] 📹 Updating individual video:', videoData.id)
    
    if (!this.hasVideoGridTarget) return
    
    // Find existing video element
    const existingVideo = this.videoGridTarget.querySelector(`[data-video-id="${videoData.id}"]`)
    
    if (existingVideo) {
      // Update existing video
      this.updateVideoElement(existingVideo, videoData)
    } else {
      // Add new video to grid
      const videoElement = this.createVideoElement(videoData)
      this.videoGridTarget.prepend(videoElement) // Add to top
    }
    
    this.addPulseEffect()
  }

  // Create video element HTML
  createVideoElement(video) {
    const videoElement = document.createElement('div')
    videoElement.className = 'video-card realtime-content'
    videoElement.setAttribute('data-video-id', video.id)
    
    videoElement.innerHTML = `
      <div class="video-thumbnail">
        <img src="${video.thumbnail_url || '/placeholder-video.jpg'}" 
             alt="${video.title}" 
             class="thumbnail-img">
        <div class="video-duration">${this.formatDuration(video.duration)}</div>
      </div>
      <div class="video-info">
        <h4 class="video-title">${this.truncateText(video.title, 60)}</h4>
        <div class="video-stats">
          <span class="video-views">${this.formatNumber(video.views)} views</span>
          <span class="video-date">${this.formatDate(video.published_at)}</span>
        </div>
        <div class="video-performance">
          <div class="performance-indicator ${this.getPerformanceClass(video.performance)}">
            ${video.performance || 'Unknown'}
          </div>
        </div>
      </div>
    `
    
    return videoElement
  }

  // Update existing video element
  updateVideoElement(element, videoData) {
    // Update views
    const viewsElement = element.querySelector('.video-views')
    if (viewsElement) {
      viewsElement.textContent = `${this.formatNumber(videoData.views)} views`
    }
    
    // Update performance indicator
    const performanceElement = element.querySelector('.performance-indicator')
    if (performanceElement) {
      performanceElement.textContent = videoData.performance || 'Unknown'
      performanceElement.className = `performance-indicator ${this.getPerformanceClass(videoData.performance)}`
    }
    
    // Add update pulse effect
    element.classList.add('realtime-updated')
    setTimeout(() => {
      element.classList.remove('realtime-updated')
    }, 600)
  }

  // Show empty state
  showEmptyState() {
    console.log('[RealtimeVideos] 📝 Showing empty state')
    
    if (this.hasVideoGridTarget) {
      this.videoGridTarget.style.display = 'none'
    }
    
    if (this.hasEmptyStateTarget) {
      this.emptyStateTarget.style.display = 'block'
    }
    
    this.hideLoading()
  }

  // Show loading state
  showLoading(text = 'Loading videos...') {
    if (this.loadingManager) {
      this.loadingManager.show(text)
    }
  }

  // Hide loading state
  hideLoading() {
    if (this.loadingManager) {
      this.loadingManager.hide()
    }
  }

  // Add pulse effect to grid
  addPulseEffect() {
    if (this.hasVideoGridTarget) {
      this.videoGridTarget.classList.add('realtime-updated')
      setTimeout(() => {
        this.videoGridTarget.classList.remove('realtime-updated')
      }, 600)
    }
  }

  // Handle theme changes
  handleThemeChange(event) {
    const newTheme = event.detail?.theme || RealtimeLoadingManager.getTheme()
    console.log('[RealtimeVideos] 🎨 Theme changed to:', newTheme)
    
    if (this.loadingManager) {
      this.loadingManager.setTheme(newTheme)
    }
  }

  // Utility methods
  formatNumber(num) {
    return new Intl.NumberFormat().format(num || 0)
  }

  formatDuration(seconds) {
    if (!seconds) return '0:00'
    const mins = Math.floor(seconds / 60)
    const secs = seconds % 60
    return `${mins}:${secs.toString().padStart(2, '0')}`
  }

  formatDate(dateString) {
    if (!dateString) return 'Unknown'
    const date = new Date(dateString)
    const now = new Date()
    const diffDays = Math.floor((now - date) / (1000 * 60 * 60 * 24))
    
    if (diffDays === 0) return 'Today'
    if (diffDays === 1) return 'Yesterday'
    if (diffDays < 7) return `${diffDays} days ago`
    if (diffDays < 30) return `${Math.floor(diffDays / 7)} weeks ago`
    return date.toLocaleDateString()
  }

  truncateText(text, maxLength) {
    if (!text || text.length <= maxLength) return text
    return text.substring(0, maxLength) + '...'
  }

  getPerformanceClass(performance) {
    switch (performance?.toLowerCase()) {
      case 'excellent': return 'performance-excellent'
      case 'good': return 'performance-good'
      case 'average': return 'performance-average'
      case 'poor': return 'performance-poor'
      default: return 'performance-unknown'
    }
  }

  // Public method to manually refresh videos
  refreshVideos() {
    console.log('[RealtimeVideos] 🔄 Manual refresh triggered')
    this.showLoading('Refreshing videos...')
    this.fetchLatestVideos()
  }
}
