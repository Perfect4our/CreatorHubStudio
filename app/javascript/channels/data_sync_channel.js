import consumer from "channels/consumer"

// Global data sync manager
class DataSyncManager {
  constructor() {
    this.subscription = null
    this.callbacks = {
      views_data_status: [],
      videos_data_status: [],
      job_completion: []
    }
  }

  // Subscribe to the data sync channel
  subscribe(userId) {
    if (this.subscription) {
      console.log('[DataSync] Already subscribed')
      return
    }

    console.log(`[DataSync] Subscribing to data sync for user ${userId}`)
    
    this.subscription = consumer.subscriptions.create(
      { channel: "DataSyncChannel" },
      {
        connected: () => {
          console.log('[DataSync] Connected to data sync channel')
          // Request initial status
          this.requestStatus()
        },

        disconnected: () => {
          console.log('[DataSync] Disconnected from data sync channel')
        },

        received: (data) => {
          console.log('[DataSync] Received:', data)
          this.handleMessage(data)
        }
      }
    )
  }

  // Unsubscribe from the channel
  unsubscribe() {
    if (this.subscription) {
      this.subscription.unsubscribe()
      this.subscription = null
      console.log('[DataSync] Unsubscribed from data sync channel')
    }
  }

  // Handle incoming messages
  handleMessage(data) {
    const { type } = data
    
    // Call registered callbacks for this message type
    if (this.callbacks[type]) {
      this.callbacks[type].forEach(callback => {
        try {
          callback(data)
        } catch (error) {
          console.error(`[DataSync] Error in callback for ${type}:`, error)
        }
      })
    }
  }

  // Register a callback for a specific data type
  onDataStatus(type, callback) {
    if (!this.callbacks[type]) {
      this.callbacks[type] = []
    }
    this.callbacks[type].push(callback)
    
    console.log(`[DataSync] Registered callback for ${type}`)
  }

  // Remove a callback
  offDataStatus(type, callback) {
    if (this.callbacks[type]) {
      const index = this.callbacks[type].indexOf(callback)
      if (index > -1) {
        this.callbacks[type].splice(index, 1)
        console.log(`[DataSync] Removed callback for ${type}`)
      }
    }
  }

  // Request current status for all data types
  requestStatus() {
    if (this.subscription) {
      this.subscription.send({ action: 'request_status' })
      console.log('[DataSync] Requested status update')
    }
  }

  // Check specific data type
  checkViewsData() {
    if (this.subscription) {
      this.subscription.send({ action: 'check_views_data' })
      console.log('[DataSync] Checking views data status')
    }
  }

  checkVideosData() {
    if (this.subscription) {
      this.subscription.send({ action: 'check_videos_data' })
      console.log('[DataSync] Checking videos data status')
    }
  }

  // Start periodic status checks
  startPeriodicChecks(intervalMs = 5000) {
    if (this.checkInterval) {
      clearInterval(this.checkInterval)
    }

    this.checkInterval = setInterval(() => {
      this.requestStatus()
    }, intervalMs)

    console.log(`[DataSync] Started periodic status checks every ${intervalMs}ms`)
  }

  // Stop periodic checks
  stopPeriodicChecks() {
    if (this.checkInterval) {
      clearInterval(this.checkInterval)
      this.checkInterval = null
      console.log('[DataSync] Stopped periodic status checks')
    }
  }

  // Cleanup method
  cleanup() {
    this.stopPeriodicChecks()
    this.unsubscribe()
    this.callbacks = {
      views_data_status: [],
      videos_data_status: [],
      job_completion: []
    }
  }
}

// Create global instance
window.dataSyncManager = new DataSyncManager()

export default window.dataSyncManager
