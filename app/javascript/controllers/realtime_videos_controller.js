// Top Videos controller with loading animation and background job polling
// Matches the pattern of platform_insights_controller.js for consistency
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["container", "loading", "videosList", "statusIndicator", "emptyState"]
  static values = { 
    userId: Number,
    theme: String
  }

  connect() {
    console.log('🎬 [RealtimeVideos] Controller connected')
    console.log('🎬 [RealtimeVideos] User ID:', this.userIdValue)
    
    // Check if we have server-rendered video content
    const hasVideos = this.hasVideosListTarget && 
                      this.videosListTarget.querySelector('.top-video-item') !== null
    
    console.log('🎬 [RealtimeVideos] Has videos:', hasVideos)
    
    if (hasVideos) {
      // We have server-rendered videos - hide loading immediately
      console.log('✅ [RealtimeVideos] Server-rendered videos detected - hiding loading')
      this.hideLoading()
      this.updateStatusIndicator('ready')
    } else {
      // No videos yet - start polling for data
      console.log('⏳ [RealtimeVideos] No videos yet - starting polling')
      this.updateStatusIndicator('loading')
      this.startPolling()
    }
    
    // Listen for dashboard refresh events
    this.boundHandleRefresh = this.handleRefresh.bind(this)
    document.addEventListener('dashboard:refresh', this.boundHandleRefresh)
  }

  disconnect() {
    console.log('🎬 [RealtimeVideos] Controller disconnecting')
    this.stopPolling()
    document.removeEventListener('dashboard:refresh', this.boundHandleRefresh)
  }

  handleRefresh(event) {
    console.log('🎬 [RealtimeVideos] Dashboard refresh triggered')
    this.refreshVideos()
  }

  startPolling() {
    // Poll every 3 seconds for video data
    this.pollingInterval = setInterval(() => {
      this.checkVideosStatus()
    }, 3000)
    
    // Also check immediately
    this.checkVideosStatus()
  }

  stopPolling() {
    if (this.pollingInterval) {
      clearInterval(this.pollingInterval)
      this.pollingInterval = null
      console.log('🎬 [RealtimeVideos] Polling stopped')
    }
  }

  async checkVideosStatus() {
    try {
      const response = await fetch('/api/v1/dashboard/top_videos.json', {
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
      
      console.log('🎬 [RealtimeVideos] Status check response:', data)

      // Check for error response
      if (data.success === false || data.error) {
        console.error('❌ [RealtimeVideos] API returned error:', data.error || 'Unknown error')
        this.updateStatusIndicator('error')
        // Don't stop polling - might be temporary
        return
      }

      if (data.ready && data.videos && data.videos.length > 0) {
        // Videos are ready! Update the display
        console.log('✅ [RealtimeVideos] Videos ready - updating display')
        this.renderVideos(data.videos)
        this.hideLoading()
        this.updateStatusIndicator('ready')
        this.stopPolling()
      } else if (data.ready && data.count === 0) {
        // No videos available (empty state, but data is ready)
        console.log('ℹ️ [RealtimeVideos] No videos available (empty state)')
        this.showEmptyState()
        this.hideLoading()
        this.updateStatusIndicator('empty')
        this.stopPolling()
      } else if (data.loading === true && data.ready === false) {
        // Still loading - keep polling
        console.log('⏳ [RealtimeVideos] Data still loading, will continue polling...')
        this.updateStatusIndicator('loading')
      }
      // else: unexpected state, keep polling
      
    } catch (error) {
      console.error('❌ [RealtimeVideos] Failed to check videos status:', error)
      // Don't stop polling on error - might be temporary network issue
    }
  }

  async refreshVideos() {
    try {
      console.log('🎬 [RealtimeVideos] Refreshing videos')
      this.showLoading()
      this.updateStatusIndicator('loading')

      const response = await fetch('/api/v1/dashboard/top_videos.json', {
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

      if (data.success && data.videos) {
        if (data.videos.length > 0) {
          this.renderVideos(data.videos)
          this.updateStatusIndicator('ready')
        } else {
          this.showEmptyState()
          this.updateStatusIndicator('empty')
        }
        this.hideLoading()
      }

    } catch (error) {
      console.error('❌ [RealtimeVideos] Failed to refresh videos:', error)
      this.hideLoading()
      this.updateStatusIndicator('error')
    }
  }

  renderVideos(videos) {
    console.log('🎬 [RealtimeVideos] Rendering', videos.length, 'videos')
    
    if (!this.hasContainerTarget) {
      console.warn('⚠️ [RealtimeVideos] Container target not found')
      return
    }

    // Hide empty state if it exists
    if (this.hasEmptyStateTarget) {
      this.emptyStateTarget.classList.add('d-none')
    }

    // Clear existing content
    this.containerTarget.innerHTML = ''

    // Render each video
    videos.forEach((video, index) => {
      const videoElement = this.createVideoElement(video, index, videos.length)
      this.containerTarget.appendChild(videoElement)
    })

    // Add "View All Videos" link
    const viewAllLink = this.createViewAllLink()
    this.containerTarget.appendChild(viewAllLink)
  }

  createVideoElement(video, index, totalVideos) {
    const div = document.createElement('div')
    div.className = `top-video-item mb-3 ${index < totalVideos - 1 ? 'border-bottom pb-3' : ''}`
    
    const thumbnailHtml = video.thumbnail_url ? 
      `<img src="${video.thumbnail_url}" alt="Video thumbnail" class="img-fluid rounded" style="width: 60px; height: 45px; object-fit: cover;">` :
      `<div class="d-flex align-items-center justify-content-center bg-light rounded" style="width: 60px; height: 45px;">
         <i class="fab fa-youtube text-danger"></i>
       </div>`

    div.innerHTML = `
      <div class="d-flex">
        <div class="video-thumbnail-small me-3 position-relative">
          ${thumbnailHtml}
        </div>
        <div class="video-info flex-grow-1">
          <a href="${video.link}" target="_blank" class="text-decoration-none">
            <h6 class="video-title-small mb-1 text-dark">${this.truncateText(video.title, 45)}</h6>
          </a>
          <div class="video-stats-small">
            <small class="text-muted d-flex flex-wrap gap-2">
              <span><i class="fas fa-eye"></i> +${this.formatNumber(video.view_gains_28d)}</span>
            </small>
            <small class="text-muted d-block mt-1">
              <i class="fab fa-youtube"></i> 
              ${video.creator_name}
            </small>
          </div>
        </div>
      </div>
    `
    
    return div
  }

  createViewAllLink() {
    const div = document.createElement('div')
    div.className = 'text-center mt-3'
    div.innerHTML = `
      <a href="/videos" class="btn btn-outline-primary btn-sm">
        <i class="fas fa-video me-1"></i>
        View All Videos
      </a>
    `
    return div
  }

  showEmptyState() {
    if (!this.hasContainerTarget) return
    
    this.containerTarget.innerHTML = `
      <div class="text-center py-3">
        <i class="fas fa-video text-muted mb-2" style="font-size: 2rem;"></i>
        <p class="text-muted mb-1">No videos found</p>
        <small class="text-muted">Videos will appear here once your accounts are synced</small>
      </div>
    `
  }

  // Show loading animation (matches views chart & KPI cards pattern)
  showLoading() {
    if (this.hasLoadingTarget) {
      this.loadingTarget.classList.remove('d-none')
      console.log('⏳ [RealtimeVideos] Loading overlay shown')
    }
  }

  // Hide loading animation with delay (matches views chart & KPI cards pattern - 300ms delay)
  hideLoading() {
    if (this.hasLoadingTarget) {
      setTimeout(() => {
        this.loadingTarget.classList.add('d-none')
        console.log('✅ [RealtimeVideos] Loading overlay hidden')
      }, 300)
    }
  }

  updateStatusIndicator(status) {
    if (!this.hasStatusIndicatorTarget) return

    const badges = {
      loading: '<span class="badge bg-secondary" title="Loading videos..."><i class="fas fa-spinner fa-spin"></i></span>',
      ready: '<span class="badge bg-success" title="Videos loaded"><i class="fas fa-check"></i></span>',
      empty: '<span class="badge bg-warning" title="No videos available"><i class="fas fa-exclamation-triangle"></i></span>',
      error: '<span class="badge bg-danger" title="Error loading videos"><i class="fas fa-times"></i></span>'
    }

    this.statusIndicatorTarget.innerHTML = badges[status] || badges.loading
  }

  // Utility functions
  truncateText(text, maxLength) {
    if (!text) return ''
    return text.length > maxLength ? text.substring(0, maxLength) + '...' : text
  }

  formatNumber(num) {
    if (!num) return '0'
    return num.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',')
  }
}

