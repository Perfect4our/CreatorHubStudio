import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["timer"]
  static values = { 
    lastUpdate: String 
  }

  connect() {
    console.log("📅 Subscriber countdown controller connected")
    this.updateTimer()
    
    // Update every second
    this.intervalId = setInterval(() => {
      this.updateTimer()
    }, 1000)
    
    // Listen for job completion broadcasts
    this.setupActionCableConnection()
    
    // Listen for channel change events (like platform insights does)
    this.boundHandleChannelChange = this.handleChannelChange.bind(this)
    document.addEventListener('dashboard:channel-changed', this.boundHandleChannelChange)
    
    // Listen for dashboard refresh events
    this.boundHandleRefresh = this.handleRefresh.bind(this)
    document.addEventListener('dashboard:refresh', this.boundHandleRefresh)
  }

  disconnect() {
    if (this.intervalId) {
      clearInterval(this.intervalId)
    }
    
    // Clean up ActionCable subscription
    if (this.subscription) {
      this.subscription.unsubscribe()
    }
    
    // Clean up event listeners
    document.removeEventListener('dashboard:channel-changed', this.boundHandleChannelChange)
    document.removeEventListener('dashboard:refresh', this.boundHandleRefresh)
  }

  updateTimer() {
    try {
      // Calculate time until next job run
      const nextRunTime = this.calculateNextJobRun()
      const now = new Date()
      const timeUntilNext = nextRunTime - now

      if (timeUntilNext <= 0) {
        // Job should run soon or is overdue
        this.timerTarget.textContent = "updating..."
        this.timerTarget.className = "text-warning"
        return
      }

      // Format the countdown
      const minutes = Math.floor(timeUntilNext / (1000 * 60))
      const seconds = Math.floor((timeUntilNext % (1000 * 60)) / 1000)
      
      const formattedTime = `${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')}`
      
      // Update display
      this.timerTarget.textContent = formattedTime
      
      // Color coding based on time remaining
      if (minutes <= 1) {
        this.timerTarget.className = "text-warning" // Yellow when < 1 min
      } else if (minutes <= 5) {
        this.timerTarget.className = "text-info" // Blue when < 5 min
      } else {
        this.timerTarget.className = "text-muted" // Gray for normal
      }

    } catch (error) {
      console.error("📅 Error updating countdown timer:", error)
      this.timerTarget.textContent = "--:--"
      this.timerTarget.className = "text-muted"
    }
  }

  calculateNextJobRun() {
    // Job runs every 15 minutes
    const JOB_INTERVAL_MS = 15 * 60 * 1000 // 15 minutes in milliseconds
    
    if (this.lastUpdateValue && this.lastUpdateValue !== '') {
      // If we have a last update time, calculate from that
      const lastUpdate = new Date(this.lastUpdateValue)
      const nextRun = new Date(lastUpdate.getTime() + JOB_INTERVAL_MS)
      
      console.log("📅 Last update:", lastUpdate.toLocaleTimeString())
      console.log("📅 Next run:", nextRun.toLocaleTimeString())
      
      return nextRun
    } else {
      // If no last update, assume next run is within 15 minutes
      const now = new Date()
      const currentMinute = now.getMinutes()
      
      // Find the next 15-minute interval (0, 15, 30, 45)
      const nextInterval = Math.ceil((currentMinute + 1) / 15) * 15
      const nextRun = new Date(now)
      
      if (nextInterval >= 60) {
        // Next hour
        nextRun.setHours(nextRun.getHours() + 1)
        nextRun.setMinutes(0)
      } else {
        nextRun.setMinutes(nextInterval)
      }
      
      nextRun.setSeconds(0)
      nextRun.setMilliseconds(0)
      
      console.log("📅 Estimated next run (no last update):", nextRun.toLocaleTimeString())
      
      return nextRun
    }
  }

  // Method to manually trigger update (called when job actually runs)
  jobCompleted() {
    console.log("📅 Job completed, resetting timer")
    this.lastUpdateValue = new Date().toISOString()
    this.updateTimer()
  }

  // Handle channel change events (like platform insights)
  handleChannelChange(event) {
    console.log("📅 Channel changed:", event.detail)
    // When channel changes, the page will be refreshed with new data
    // The timer will automatically pick up the new lastUpdateValue from the server
    // No additional action needed here as the page refresh handles it
  }

  // Handle dashboard refresh events
  handleRefresh(event) {
    console.log("📅 Dashboard refresh triggered")
    // When dashboard refreshes, timer data will be updated
    // No additional action needed as page refresh handles it
  }

  setupActionCableConnection() {
    try {
      // Check if ActionCable is available
      if (typeof window.App === 'undefined' || !window.App.cable) {
        console.log("📅 ActionCable not available, countdown will work without real-time updates")
        return
      }

      // Subscribe to subscriber countdown channel
      this.subscription = window.App.cable.subscriptions.create("SubscriberCountdownChannel", {
        received: (data) => {
          console.log("📅 Received broadcast:", data)
          
          if (data.type === 'job_completed') {
            // Update last update time and reset timer
            this.lastUpdateValue = data.timestamp
            this.updateTimer()
            
            // Show brief "Updated!" message
            const originalText = this.timerTarget.textContent
            this.timerTarget.textContent = "Updated!"
            this.timerTarget.className = "text-success"
            
            setTimeout(() => {
              this.updateTimer() // Return to normal countdown
            }, 2000)
          }
        },
        
        connected: () => {
          console.log("📅 Connected to subscriber countdown channel")
        },
        
        disconnected: () => {
          console.log("📅 Disconnected from subscriber countdown channel")
        }
      })
    } catch (error) {
      console.warn("📅 Could not setup ActionCable connection:", error)
    }
  }
}