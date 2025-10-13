// realtime_dashboard_controller.js
// Purpose: Handle real-time KPI and chart updates via ActionCable for dashboard
// Listens for "kpi_update" and "chart_update" messages and updates DOM accordingly

import { Controller } from "@hotwired/stimulus"
import consumer from "../channels/consumer"

export default class extends Controller {
  static targets = ["subscribers", "views", "watchTime", "revenue", "lastUpdate"]
  static values = {
    userId: Number,
    accountId: Number
  }

  connect() {
    console.log("[RealtimeDashboard] Connected", { 
      userId: this.userIdValue, 
      accountId: this.accountIdValue 
    })
    
    this.subscription = consumer.subscriptions.create(
      { channel: "DataSyncChannel", user_id: this.userIdValue },
      {
        received: (data) => this.handleMessage(data)
      }
    )
  }

  disconnect() {
    if (this.subscription) {
      consumer.subscriptions.remove(this.subscription)
    }
  }

  handleMessage(data) {
    console.log("[RealtimeDashboard] Message received:", data)
    
    switch(data.type) {
      case "kpi_update":
        this.updateKPIs(data)
        break
      case "chart_update":
        this.updateChart(data)
        break
      default:
        console.log("[RealtimeDashboard] Unknown message type:", data.type)
    }
  }

  updateKPIs(message) {
    // Only update if the account_id matches (for multi-account support)
    if (this.hasAccountIdValue && message.account_id !== this.accountIdValue) {
      console.log("[RealtimeDashboard] Ignoring KPI update for different account")
      return
    }

    const kpi = message.data
    console.log("[RealtimeDashboard] Updating KPIs:", kpi)

    // Update DOM elements if targets exist
    if (this.hasSubscribersTarget) {
      this.subscribersTarget.textContent = this.formatNumber(kpi.subscribers || 0)
      this.animateElement(this.subscribersTarget)
    }
    
    if (this.hasViewsTarget) {
      this.viewsTarget.textContent = this.formatNumber(kpi.views || 0)
      this.animateElement(this.viewsTarget)
    }
    
    if (this.hasWatchTimeTarget) {
      this.watchTimeTarget.textContent = this.formatNumber(kpi.watch_time || 0)
      this.animateElement(this.watchTimeTarget)
    }
    
    if (this.hasRevenueTarget) {
      this.revenueTarget.textContent = `$${(kpi.revenue || 0).toFixed(2)}`
      this.animateElement(this.revenueTarget)
    }

    if (this.hasLastUpdateTarget && kpi.last_updated_at) {
      this.lastUpdateTarget.textContent = this.formatTimestamp(kpi.last_updated_at)
    }

    // Dispatch custom event for other controllers to react
    this.element.dispatchEvent(new CustomEvent('dashboard:kpi-updated', {
      detail: kpi,
      bubbles: true
    }))
  }

  updateChart(message) {
    // Only update if the account_id matches
    if (this.hasAccountIdValue && message.account_id !== this.accountIdValue) {
      console.log("[RealtimeDashboard] Ignoring chart update for different account")
      return
    }

    const chartData = message.data
    console.log("[RealtimeDashboard] Updating chart:", chartData)

    // Dispatch event for chart controllers to handle
    this.element.dispatchEvent(new CustomEvent('dashboard:chart-updated', {
      detail: chartData,
      bubbles: true
    }))
  }

  // Utility methods

  formatNumber(num) {
    return new Intl.NumberFormat('en-US').format(num)
  }

  formatTimestamp(isoString) {
    try {
      const date = new Date(isoString)
      const now = new Date()
      const seconds = Math.floor((now - date) / 1000)
      
      if (seconds < 60) return "Just now"
      if (seconds < 3600) return `${Math.floor(seconds / 60)}m ago`
      if (seconds < 86400) return `${Math.floor(seconds / 3600)}h ago`
      return date.toLocaleDateString()
    } catch (e) {
      return isoString
    }
  }

  animateElement(element) {
    // Add pulse animation class
    element.classList.add('counter-pulse')
    setTimeout(() => {
      element.classList.remove('counter-pulse')
    }, 600)
  }
}

