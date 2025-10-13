// Bootstrap Progress Controller
// Purpose: Subscribe to ActionCable for real-time bootstrap progress updates after OAuth

import { Controller } from "@hotwired/stimulus"
import consumer from "../channels/consumer"

export default class extends Controller {
  static targets = ["progress", "status", "container"]

  connect() {
    const uuid = this.element.dataset.bootstrapUuid
    if (!uuid) {
      console.log("[BootstrapProgress] No UUID provided, skipping subscription")
      return
    }

    console.log("[BootstrapProgress] Subscribing to bootstrap:" + uuid)
    
    this.subscription = consumer.subscriptions.create(
      { channel: "DataSyncChannel", bootstrap_uuid: uuid },
      {
        connected: () => {
          console.log("[BootstrapProgress] Connected to DataSyncChannel")
        },
        disconnected: () => {
          console.log("[BootstrapProgress] Disconnected from DataSyncChannel")
        },
        received: (data) => {
          console.log("[BootstrapProgress] Received:", data)
          this.handleEvent(data)
        }
      }
    )
  }

  disconnect() {
    if (this.subscription) {
      console.log("[BootstrapProgress] Unsubscribing from channel")
      consumer.subscriptions.remove(this.subscription)
    }
  }

  handleEvent(data) {
    if (!data || !data.event) return

    const { event, msg, progress, step } = data

    if (event === "started") {
      this.showContainer()
      this.updateStatus("🚀 Starting sync...")
      this.updateProgress(progress || 0)
    } else if (event === "progress") {
      this.updateStatus(`⏳ ${msg || `Fetching ${step}...`}`)
      this.updateProgress(progress || 50)
    } else if (event === "complete") {
      this.updateStatus("✅ Done! Loading your dashboard...")
      this.updateProgress(100)
      // Wait 2 seconds then reload charts and hide progress
      setTimeout(() => {
        this.hideContainer()
        this.reloadCharts()
      }, 2000)
    } else if (event === "error") {
      this.updateStatus(`❌ Error: ${msg || "Something went wrong"}`)
      this.updateProgress(0)
      // Hide after 5 seconds
      setTimeout(() => this.hideContainer(), 5000)
    }
  }

  updateStatus(text) {
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = text
    }
  }

  updateProgress(value) {
    if (this.hasProgressTarget) {
      this.progressTarget.value = value
    }
  }

  showContainer() {
    if (this.hasContainerTarget) {
      this.containerTarget.style.display = "block"
    }
  }

  hideContainer() {
    if (this.hasContainerTarget) {
      this.containerTarget.style.display = "none"
    }
  }

  reloadCharts() {
    // Dispatch custom event to trigger chart reload
    console.log("[BootstrapProgress] Triggering charts reload")
    document.dispatchEvent(new CustomEvent("charts:reload"))
    
    // Also reload the page if charts don't respond
    setTimeout(() => {
      window.location.reload()
    }, 1000)
  }
}

