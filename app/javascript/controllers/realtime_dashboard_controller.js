import { Controller } from "@hotwired/stimulus"
import React from "react"
import { createRoot } from "react-dom/client"
import ViewsChartWithRealtime from "components/ViewsChartWithRealtime"
import VideoListWithRealtime from "components/VideoListWithRealtime"
import dataSyncManager from "../channels/data_sync_channel"

// Connects to data-controller="realtime-dashboard"
export default class extends Controller {
  static targets = ["viewsChart", "videoList"]
  static values = { 
    userId: Number,
    initialMetrics: Array,
    initialVideos: Array,
    theme: String
  }

  connect() {
    console.log('[RealtimeDashboard] Controller connected for user:', this.userIdValue)
    
    this.viewsChartRoot = null
    this.videoListRoot = null
    
    // Initialize components
    this.initializeComponents()
  }

  disconnect() {
    console.log('[RealtimeDashboard] Controller disconnecting')
    
    // Cleanup React roots
    if (this.viewsChartRoot) {
      this.viewsChartRoot.unmount()
      this.viewsChartRoot = null
    }
    
    if (this.videoListRoot) {
      this.videoListRoot.unmount()
      this.videoListRoot = null
    }
    
    // Cleanup data sync manager
    dataSyncManager.cleanup()
  }

  initializeComponents() {
    // Initialize Views Chart
    if (this.hasViewsChartTarget) {
      this.initializeViewsChart()
    }
    
    // Initialize Video List
    if (this.hasVideoListTarget) {
      this.initializeVideoList()
    }
  }

  initializeViewsChart() {
    console.log('[RealtimeDashboard] Initializing Views Chart')
    
    // Clear existing content
    this.viewsChartTarget.innerHTML = ''
    
    // Create React root
    this.viewsChartRoot = createRoot(this.viewsChartTarget)
    
    // Render component
    this.viewsChartRoot.render(
      React.createElement(ViewsChartWithRealtime, {
        initialMetrics: this.initialMetricsValue || [],
        theme: this.themeValue || 'light',
        userId: this.userIdValue
      })
    )
  }

  initializeVideoList() {
    console.log('[RealtimeDashboard] Initializing Video List')
    
    // Clear existing content
    this.videoListTarget.innerHTML = ''
    
    // Create React root
    this.videoListRoot = createRoot(this.videoListTarget)
    
    // Render component
    this.videoListRoot.render(
      React.createElement(VideoListWithRealtime, {
        initialVideos: this.initialVideosValue || [],
        theme: this.themeValue || 'light',
        userId: this.userIdValue
      })
    )
  }

  // Called when theme changes
  themeValueChanged() {
    console.log('[RealtimeDashboard] Theme changed to:', this.themeValue)
    
    // Re-render components with new theme
    this.initializeComponents()
  }

  // Called when initial data changes
  initialMetricsValueChanged() {
    if (this.hasViewsChartTarget && this.viewsChartRoot) {
      console.log('[RealtimeDashboard] Initial metrics updated, re-rendering views chart')
      this.initializeViewsChart()
    }
  }

  initialVideosValueChanged() {
    if (this.hasVideoListTarget && this.videoListRoot) {
      console.log('[RealtimeDashboard] Initial videos updated, re-rendering video list')
      this.initializeVideoList()
    }
  }

  // Method to manually trigger data refresh
  refreshData() {
    console.log('[RealtimeDashboard] Manually refreshing data')
    dataSyncManager.requestStatus()
  }

  // Method to check if data sync is connected
  isConnected() {
    return dataSyncManager.subscription !== null
  }
}
