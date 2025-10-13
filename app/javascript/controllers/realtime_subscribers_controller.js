// Live Subscribers controller with loading animation and background job polling
// Matches the pattern of realtime_videos_controller.js and platform_insights_controller.js for consistency
import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"

export default class extends Controller {
  static targets = ["count", "velocity", "change", "lastUpdate", "loading"]
  static values = { 
    userId: Number,
    theme: String,
    initialCount: Number
  }

  connect() {
    console.log('🔴 [RealtimeSubscribers] Controller connecting...')
    
    // Check if we have server-rendered subscriber data (non-zero count)
    const hasData = this.initialCountValue > 0
    
    if (hasData) {
      // We have server-rendered data - hide loading immediately
      this.hideLoading()
    } else {
      // No data yet - start polling
      this.startPolling()
    }
    
    // Listen for dashboard refresh events
    this.boundHandleRefresh = this.handleRefresh.bind(this)
    document.addEventListener('dashboard:refresh', this.boundHandleRefresh)
    
    // Listen for scheduled job events from ActionCable or countdown
    this.boundHandleJobStart = this.handleJobStart.bind(this)
    this.boundHandleJobComplete = this.handleJobComplete.bind(this)
    document.addEventListener('subscribers:job-started', this.boundHandleJobStart)
    document.addEventListener('subscribers:job-completed', this.boundHandleJobComplete)
    
    // Connect to ActionCable for real-time updates
    this.setupActionCable()
    
    // Listen for top-of-hour job runs (hourly at :00)
    this.checkForScheduledJobRun()
    this.scheduledCheckInterval = setInterval(() => {
      this.checkForScheduledJobRun()
    }, 60000) // Check every minute
  }

  disconnect() {
    this.stopPolling()
    if (this.scheduledCheckInterval) {
      clearInterval(this.scheduledCheckInterval)
    }
    
    // Disconnect ActionCable
    if (this.subscription) {
      this.subscription.unsubscribe()
    }
    
    document.removeEventListener('dashboard:refresh', this.boundHandleRefresh)
    document.removeEventListener('subscribers:job-started', this.boundHandleJobStart)
    document.removeEventListener('subscribers:job-completed', this.boundHandleJobComplete)
  }

  handleRefresh(event) {
    this.refreshSubscribers()
  }

  startPolling() {
    // Poll every 3 seconds for subscriber data
    this.pollingInterval = setInterval(() => {
      this.checkSubscribersStatus()
    }, 3000)
    
    // Also check immediately
    this.checkSubscribersStatus()
  }

  stopPolling() {
    if (this.pollingInterval) {
      clearInterval(this.pollingInterval)
      this.pollingInterval = null
    }
  }

  async checkSubscribersStatus() {
    try {
      const response = await fetch('/api/v1/dashboard/live_subscribers.json', {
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

      // Check for error response
      if (data.success === false || data.error) {
        console.error('❌ [RealtimeSubscribers] API error:', data.error || 'Unknown error')
        return
      }

      if (data.ready === true && data.subscribers !== undefined) {
        // Subscriber data is ready! Update the display (even if count is 0)
        this.updateSubscriberData(data.subscribers)
        this.hideLoading()
        this.stopPolling()
      }
      
    } catch (error) {
      console.error('❌ [RealtimeSubscribers] Failed to check subscriber status:', error)
      // Don't stop polling on error - might be temporary network issue
    }
  }

  async refreshSubscribers() {
    try {
      this.showLoading()

      const response = await fetch('/api/v1/dashboard/live_subscribers.json', {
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

      if (data.success && data.subscribers !== undefined) {
        this.updateSubscriberData(data.subscribers)
      }
      
      this.hideLoading()

    } catch (error) {
      console.error('❌ [RealtimeSubscribers] Refresh error:', error)
      this.hideLoading()
    }
  }

  updateSubscriberData(data) {
    
    // Update count (handle 0 and null/undefined)
    if (this.hasCountTarget) {
      const total = data.total !== undefined && data.total !== null ? data.total : 0
      this.countTarget.textContent = this.formatNumber(total)
      this.animateElement(this.countTarget)
    }
    
    // Update velocity
    if (this.hasVelocityTarget && data.hourly_velocity !== undefined) {
      if (data.hourly_velocity > 0) {
        this.velocityTarget.innerHTML = `<i class="fas fa-trend-up me-1"></i>${data.hourly_velocity.toFixed(1)}/hr`
      } else if (data.hourly_velocity < 0) {
        this.velocityTarget.innerHTML = `<i class="fas fa-trend-down me-1"></i>${Math.abs(data.hourly_velocity).toFixed(1)}/hr`
      } else {
        this.velocityTarget.innerHTML = `<i class="fas fa-minus me-1"></i>0/hr`
      }
    }
    
    // Update daily change
    if (this.hasChangeTarget) {
      if (data.daily_gain > 0) {
        this.changeTarget.innerHTML = `<i class="fas fa-arrow-up me-1"></i>+${data.daily_gain} today`
      } else if (data.daily_loss > 0) {
        this.changeTarget.innerHTML = `<i class="fas fa-arrow-down me-1"></i>-${data.daily_loss} today`
      } else {
        this.changeTarget.innerHTML = `<i class="fas fa-minus me-1"></i>0 today`
      }
    }
    
    // Update last update time
    if (this.hasLastUpdateTarget && data.last_update) {
      this.lastUpdateTarget.innerHTML = `<i class="fas fa-clock me-1"></i>${this.formatTimeAgo(data.last_update)}`
    }
  }

  // Check if scheduled job should be running (top of each hour)
  checkForScheduledJobRun() {
    const now = new Date()
    const minutes = now.getMinutes()
    
    // If we're within the first 3 minutes of the hour, assume job might be running
    if (minutes < 3 && !this.jobCheckInProgress) {
      this.jobCheckInProgress = true
      this.handleJobStart()
      
      // Clear flag after 5 minutes
      setTimeout(() => {
        this.jobCheckInProgress = false
      }, 300000)
    }
  }

  // Handle job start event
  handleJobStart() {
    this.showLoading()
    this.startPollingForJobCompletion()
  }

  // Handle job complete event
  handleJobComplete() {
    this.refreshSubscribers()
  }

  // Poll for job completion
  startPollingForJobCompletion() {
    // Clear any existing polling
    if (this.jobPollingInterval) {
      clearInterval(this.jobPollingInterval)
    }
    
    // Poll every 3 seconds
    this.jobPollingInterval = setInterval(async () => {
      await this.checkAndRefreshData()
    }, 3000)
    
    // Stop polling after 5 minutes
    setTimeout(() => {
      if (this.jobPollingInterval) {
        clearInterval(this.jobPollingInterval)
        this.jobPollingInterval = null
        this.hideLoading()
      }
    }, 300000)
  }

  async checkAndRefreshData() {
    try {
      const response = await fetch('/api/v1/dashboard/live_subscribers.json', {
        method: 'GET',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })

      if (!response.ok) {
        return
      }

      const data = await response.json()

      if (data.success && data.subscribers !== undefined) {
        this.updateSubscriberData(data.subscribers)
        this.hideLoading()
        
        // Stop polling once we get data
        if (this.jobPollingInterval) {
          clearInterval(this.jobPollingInterval)
          this.jobPollingInterval = null
        }
      }
    } catch (error) {
      console.error('❌ [RealtimeSubscribers] Polling error:', error)
    }
  }

  // Show loading animation (matches views chart & KPI cards pattern)
  showLoading() {
    if (this.hasLoadingTarget) {
      this.loadingTarget.classList.remove('d-none')
    }
  }

  // Hide loading animation with delay (matches views chart & KPI cards pattern - 300ms delay)
  hideLoading() {
    if (this.hasLoadingTarget) {
      setTimeout(() => {
        this.loadingTarget.classList.add('d-none')
      }, 300)
    }
  }

  // Animate element with pulse effect
  animateElement(element) {
    element.classList.add('counter-pulse-update')
    setTimeout(() => {
      element.classList.remove('counter-pulse-update')
    }, 600)
  }

  // Utility functions
  formatNumber(num) {
    if (!num && num !== 0) return '0'
    return num.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',')
  }

  formatTimeAgo(timestamp) {
    if (!timestamp) return '--:--'
    
    const now = new Date()
    const then = new Date(timestamp)
    const seconds = Math.floor((now - then) / 1000)
    
    if (seconds < 60) return 'just now'
    if (seconds < 3600) return `${Math.floor(seconds / 60)} min ago`
    if (seconds < 86400) return `${Math.floor(seconds / 3600)} hr ago`
    return `${Math.floor(seconds / 86400)} days ago`
  }

  // Setup ActionCable connection for real-time subscriber updates
  setupActionCable() {
    try {
      console.log('🔌 [RealtimeSubscribers] Setting up ActionCable connection...')
      
      this.cable = createConsumer()
      
      this.subscription = this.cable.subscriptions.create(
        { channel: 'DataSyncChannel', user_id: this.userIdValue },
        {
          connected: () => {
            console.log('✅ [RealtimeSubscribers] ActionCable connected')
          },
          
          disconnected: () => {
            console.log('❌ [RealtimeSubscribers] ActionCable disconnected')
          },
          
          received: (data) => {
            console.log('📡 [RealtimeSubscribers] Received message:', data)
            
            // Handle job started message - show loading animation
            if (data.type === 'subscriber_job_started') {
              console.log('🔄 [RealtimeSubscribers] Subscriber job started - showing loading')
              this.showLoading()
            }
            
            // Handle KPI updates from the job - update data and hide loading
            if (data.type === 'kpi_update' && data.data) {
              console.log('📡 [RealtimeSubscribers] Processing KPI update:', data.data)
              
              // Update the display with the new subscriber data
              const subscriberData = {
                total: data.data.subscribers || 0,
                daily_gain: data.data.daily_subscriber_gain || 0,
                daily_loss: data.data.daily_subscriber_loss || 0,
                hourly_velocity: data.data.hourly_velocity || 0.0,
                last_update: data.data.last_updated_at
              }
              
              this.updateSubscriberData(subscriberData)
              
              // Hide loading and show success animation
              this.hideLoading()
              
              if (this.hasCountTarget) {
                this.animateElement(this.countTarget)
              }
              
              console.log('✅ [RealtimeSubscribers] Subscriber data updated via ActionCable!')
            }
          }
        }
      )
      
      console.log('✅ [RealtimeSubscribers] ActionCable subscription created')
    } catch (error) {
      console.error('❌ [RealtimeSubscribers] Failed to setup ActionCable:', error)
    }
  }
}

