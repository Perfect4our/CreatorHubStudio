/**
 * DataSyncChannel - Simplified for Critical Notifications Only
 * This file is kept for backward compatibility but is now minimal
 * Most functionality has been moved to HTTP polling via PollingManager
 * Only handles critical real-time notifications that can't wait for polling
 */
import consumer from "channels/consumer"

// Simplified data sync manager for critical notifications only
class DataSyncManager {
  constructor() {
    this.subscription = null
    this.callbacks = {
      // Only critical real-time events
      live_subscriber_update: [],
      token_expiration_warning: [],
      critical_error: [],
      platform_status_change: [],
      quota_warning: [],
      milestone_achieved: [],
      security_alert: []
    }
  }

  // Subscribe to critical notifications only
  subscribe(userId) {
    if (this.subscription) {
      console.log('[DataSync] Already subscribed to critical notifications')
      return
    }

    console.log(`[DataSync] Subscribing to critical notifications for user ${userId}`)
    
    this.subscription = consumer.subscriptions.create(
      { channel: "DataSyncChannel" },
      {
        connected: () => {
          console.log('[DataSync] Connected to critical notifications channel')
        },

        disconnected: () => {
          console.log('[DataSync] Disconnected from critical notifications channel')
        },

        received: (data) => {
          console.log('[DataSync] Received critical notification:', data)
          
          // Only handle critical notification types
          const criticalTypes = Object.keys(this.callbacks)
          
          if (criticalTypes.includes(data.type)) {
            this.triggerCallbacks(data.type, data)
          } else {
            // Log deprecated usage
            console.warn(`[DataSync] DEPRECATED: Received non-critical event '${data.type}'. This should be handled by HTTP polling.`)
          }
        }
      }
    )
  }

  // Unsubscribe from the channel
  unsubscribe() {
    if (this.subscription) {
      console.log('[DataSync] Unsubscribing from critical notifications')
      this.subscription.unsubscribe()
      this.subscription = null
    }
  }

  // Register callback for critical events only
  onCriticalEvent(eventType, callback) {
    if (!this.callbacks[eventType]) {
      console.warn(`[DataSync] Unknown critical event type: ${eventType}`)
      return
    }

    this.callbacks[eventType].push(callback)
    console.log(`[DataSync] Registered callback for critical event: ${eventType}`)
  }

  // Remove callback
  offCriticalEvent(eventType, callback) {
    if (!this.callbacks[eventType]) return

    const index = this.callbacks[eventType].indexOf(callback)
    if (index > -1) {
      this.callbacks[eventType].splice(index, 1)
      console.log(`[DataSync] Removed callback for critical event: ${eventType}`)
    }
  }

  // Trigger callbacks for an event
  triggerCallbacks(eventType, data) {
    if (!this.callbacks[eventType]) return

    this.callbacks[eventType].forEach(callback => {
      try {
        callback(data)
      } catch (error) {
        console.error(`[DataSync] Error in callback for ${eventType}:`, error)
      }
    })
  }

  // =====================================================================
  // DEPRECATED METHODS - Kept for backward compatibility
  // These methods now do nothing as functionality moved to HTTP polling
  // =====================================================================

  on(eventType, callback) {
    console.warn(`[DataSync] DEPRECATED: on('${eventType}') - Use HTTP polling or onCriticalEvent() for critical notifications`)
    
    // Only register if it's a critical event type
    if (this.callbacks[eventType]) {
      this.onCriticalEvent(eventType, callback)
    }
  }

  off(eventType, callback) {
    console.warn(`[DataSync] DEPRECATED: off('${eventType}') - Use HTTP polling or offCriticalEvent() for critical notifications`)
    
    if (this.callbacks[eventType]) {
      this.offCriticalEvent(eventType, callback)
    }
  }

  checkViewsData() {
    console.warn('[DataSync] DEPRECATED: checkViewsData() - Use HTTP polling /api/v1/realtime/charts')
  }

  checkVideosData() {
    console.warn('[DataSync] DEPRECATED: checkVideosData() - Use HTTP polling /api/v1/realtime/videos')
  }

  checkKpiData() {
    console.warn('[DataSync] DEPRECATED: checkKpiData() - Use HTTP polling /api/v1/realtime/kpis')
  }

  checkSubscriberData() {
    console.warn('[DataSync] DEPRECATED: checkSubscriberData() - Use HTTP polling /api/v1/realtime/kpis')
  }

  requestStatus() {
    console.warn('[DataSync] DEPRECATED: requestStatus() - Use HTTP polling /api/v1/realtime/job_status')
  }

  startPeriodicChecks() {
    console.warn('[DataSync] DEPRECATED: startPeriodicChecks() - Use PollingManager for data updates')
  }

  stopPeriodicChecks() {
    console.warn('[DataSync] DEPRECATED: stopPeriodicChecks() - Use PollingManager for data updates')
  }

  destroy() {
    this.unsubscribe()
    this.callbacks = {}
  }
}

// Export singleton instance
const dataSyncManager = new DataSyncManager()
export default dataSyncManager

// Clean up on page unload
window.addEventListener('beforeunload', () => {
  dataSyncManager.destroy()
})