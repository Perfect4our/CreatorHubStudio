import { Controller } from "@hotwired/stimulus"
import React from "react"
import { createRoot } from "react-dom/client"
import ViewsChartWithRealtime from "components/ViewsChartWithRealtime"
// VideoListWithRealtime component removed
import dataSyncManager from "channels/data_sync_channel"

// Connects to data-controller="realtime-dashboard"
export default class extends Controller {
  static targets = ["viewsChart"]
  static values = { 
    userId: Number,
    initialMetrics: Array,
    multiChannelData: Object,
    theme: String,
    forceInitialLoading: Boolean,
    usingCachedData: Boolean,
    cacheTimestamp: String
  }

  connect() {
    console.log('[RealtimeDashboard] Controller connected for user:', this.userIdValue)
    
    // Debug Stimulus values in development
    if (window.DEBUG_VIEWS || new URLSearchParams(window.location.search).get('debug') === 'true') {
      console.log('[RealtimeDashboard] Debug - Raw data attributes:');
      console.log('  userId:', this.data.get('userId'));
      console.log('  initialMetrics:', this.data.get('initialMetrics'));
      // initialVideos removed
      console.log('  theme:', this.data.get('theme'));
    }
    
    this.viewsChartRoot = null
    // Video list component removed
    
    // Initialize components with error handling
    try {
      this.initializeComponents()
    } catch (error) {
      console.error('[RealtimeDashboard] Error during initialization:', error);
      // Continue anyway - individual components have their own error handling
      setTimeout(() => this.initializeComponents(), 100);
    }
  }

  disconnect() {
    console.log('[RealtimeDashboard] Controller disconnecting')
    
    // Cleanup React roots
    if (this.viewsChartRoot) {
      this.viewsChartRoot.unmount()
      this.viewsChartRoot = null
    }
    
    // Video list component removed
    
    // Cleanup data sync manager
    dataSyncManager.cleanup()
  }

  initializeComponents() {
    // Initialize Views Chart
    if (this.hasViewsChartTarget) {
      this.initializeViewsChart()
    }
    
    // Video list component removed
  }

  initializeViewsChart() {
    console.log('[RealtimeDashboard] Initializing Views Chart')
    
    try {
      // Clear existing content
      this.viewsChartTarget.innerHTML = ''
      
      // Safely get metrics with validation
      let safeMetrics = [];
      try {
        safeMetrics = this.initialMetricsValue || [];
        console.log('[RealtimeDashboard] Metrics from Stimulus:', safeMetrics);
        
        // Validate metrics data structure
        if (Array.isArray(safeMetrics)) {
          safeMetrics = safeMetrics.filter(item => 
            item && 
            typeof item === 'object' && 
            item.date && 
            typeof item.views === 'number'
          );
          console.log('[RealtimeDashboard] Filtered valid metrics:', safeMetrics.length);
        } else {
          console.warn('[RealtimeDashboard] Initial metrics is not an array, resetting to empty');
          safeMetrics = [];
        }
      } catch (e) {
        console.error('[RealtimeDashboard] Error accessing initialMetricsValue:', e);
        safeMetrics = [];
      }
      
      // Create React root
      this.viewsChartRoot = createRoot(this.viewsChartTarget)
      
      // Get multi-channel data safely
      let multiChannelData = null;
      try {
        // Check if the attribute exists first
        if (this.data.has('multiChannelData')) {
          multiChannelData = this.multiChannelDataValue;
          console.log('[RealtimeDashboard] Multi-channel data found:', multiChannelData);
        } else {
          console.log('[RealtimeDashboard] No multi-channel data attribute - single channel mode');
          multiChannelData = null;
        }
      } catch (e) {
        console.log('[RealtimeDashboard] Error parsing multi-channel data:', e);
        multiChannelData = null;
      }

      // Render component with safe data and cache information
      this.viewsChartRoot.render(
        React.createElement(ViewsChartWithRealtime, {
          initialMetrics: safeMetrics,
          multiChannelData: multiChannelData,
          theme: this.themeValue || 'light',
          userId: this.userIdValue,
          forceInitialLoading: this.forceInitialLoadingValue || false,
          usingCachedData: this.usingCachedDataValue || false,
          cacheTimestamp: this.cacheTimestampValue || null
        })
      )
    } catch (error) {
      console.error('[RealtimeDashboard] Error initializing views chart:', error);
      // Render error state
      this.viewsChartTarget.innerHTML = `
        <div class="text-center py-5">
          <div class="text-muted">
            <i class="fas fa-exclamation-triangle mb-2"></i>
            <p>Chart temporarily unavailable</p>
            <small>Check console for details</small>
          </div>
        </div>
      `;
    }
  }

  // initializeVideoList method removed - component no longer used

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

  // initialVideosValueChanged method removed - component no longer used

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
