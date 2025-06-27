import consumer from "channels/consumer"

// Use turbo:load for production compatibility instead of DOMContentLoaded
document.addEventListener('turbo:load', () => {
  const liveCounterElement = document.getElementById('live-user-count')
  
  if (liveCounterElement) {
    const subscription = consumer.subscriptions.create("LiveCounterChannel", {
      connected() {
        console.log("Connected to LiveCounterChannel")
      },

      disconnected() {
        console.log("Disconnected from LiveCounterChannel")
      },

      received(data) {
        if (data.count !== undefined) {
          liveCounterElement.textContent = data.count
          console.log("Updated live user count:", data.count)
        }
      }
    })
    
    // Store subscription for cleanup if needed
    liveCounterElement._liveCounterSubscription = subscription
  }
})
