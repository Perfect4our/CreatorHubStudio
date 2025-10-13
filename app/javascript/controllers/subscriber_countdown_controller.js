import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["timer"]
  static values = { 
    lastUpdate: String 
  }

  connect() {
    console.log("📅 Subscriber countdown controller connected")
    
    // Only start if we have a timer target
    if (this.hasTimerTarget) {
      this.updateTimer()
      
      // Update every second
      this.intervalId = setInterval(() => {
        this.updateTimer()
      }, 1000)
    } else {
      console.warn("📅 No timer target found - countdown will not display")
    }
    
    // Listen for subscriber count updates
    this.boundHandleSubscriberUpdate = this.handleSubscriberUpdate.bind(this)
    document.addEventListener('subscriber-count-updated', this.boundHandleSubscriberUpdate)
    
    // Listen for dashboard refresh events
    this.boundHandleRefresh = this.handleRefresh.bind(this)
    document.addEventListener('dashboard:refresh', this.boundHandleRefresh)
  }

  disconnect() {
    if (this.intervalId) {
      clearInterval(this.intervalId)
    }
    
    // Clean up event listeners
    document.removeEventListener('subscriber-count-updated', this.boundHandleSubscriberUpdate)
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
        
        // Trigger job started event for subscriber controller
        if (!this.jobStartTriggered) {
          this.jobStartTriggered = true
          console.log("📅 Triggering subscriber job start event")
          document.dispatchEvent(new CustomEvent('subscribers:job-started'))
          
          // Reset flag after 5 minutes
          setTimeout(() => {
            this.jobStartTriggered = false
          }, 300000)
        }
        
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
    // Job runs every hour at the top of the hour (XX:00:00)
    // As configured in sidekiq_scheduler.yml: "0 * * * *"
    const now = new Date()
    const nextRun = new Date(now)
    
    // Set to next top of hour
    nextRun.setHours(nextRun.getHours() + 1)
    nextRun.setMinutes(0)
    nextRun.setSeconds(0)
    nextRun.setMilliseconds(0)
    
    return nextRun
  }

  // Method to manually trigger update (called when job actually runs)
  jobCompleted() {
    console.log("📅 Job completed, resetting timer")
    this.lastUpdateValue = new Date().toISOString()
    this.updateTimer()
  }

  // Handle subscriber count manual updates
  handleSubscriberUpdate(event) {
    console.log("📅 Subscriber count updated:", event.detail)
    // When manual edit happens, show brief message
    if (this.hasTimerTarget && event.detail.manually_set) {
      const originalText = this.timerTarget.textContent
      const originalClass = this.timerTarget.className
      
      this.timerTarget.textContent = "Edited"
      this.timerTarget.className = "text-warning"
      
      setTimeout(() => {
        this.updateTimer() // Return to countdown
      }, 2000)
    }
  }

  // Handle dashboard refresh events
  handleRefresh(event) {
    console.log("📅 Dashboard refresh triggered")
    if (this.hasTimerTarget) {
      this.updateTimer()
    }
  }
}