import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["content"]
  static values = { 
    selectedChannel: String,
    refreshEndpoint: String
  }

  connect() {
    console.log('🎯 Platform Insights controller connected');
    console.log('🎯 Selected channel:', this.selectedChannelValue);
    
    // Listen for channel selection changes from dashboard controller
    this.boundHandleChannelChange = this.handleChannelChange.bind(this);
    document.addEventListener('dashboard:channel-changed', this.boundHandleChannelChange);
    
    // Listen for refresh events from metrics loader
    this.boundHandleRefresh = this.handleRefresh.bind(this);
    document.addEventListener('dashboard:refresh', this.boundHandleRefresh);
  }

  disconnect() {
    document.removeEventListener('dashboard:channel-changed', this.boundHandleChannelChange);
    document.removeEventListener('dashboard:refresh', this.boundHandleRefresh);
  }

  handleChannelChange(event) {
    console.log('🎯 Platform Insights: Channel changed to:', event.detail.channel);
    this.selectedChannelValue = event.detail.channel;
    
    // Refresh platform insights data
    this.refreshData();
  }

  handleRefresh(event) {
    console.log('🎯 Platform Insights: Dashboard refresh triggered');
    this.refreshData();
  }

  async refreshData() {
    try {
      console.log('🎯 Platform Insights: Refreshing data for channel:', this.selectedChannelValue);
      
      // Build URL with current channel and time window parameters
      const urlParams = new URLSearchParams(window.location.search);
      if (this.selectedChannelValue && this.selectedChannelValue !== 'all') {
        urlParams.set('channel', this.selectedChannelValue);
      } else {
        urlParams.delete('channel');
      }
      
      const refreshUrl = `/api/v1/platform_insights?${urlParams.toString()}`;
      
      const response = await fetch(refreshUrl, {
        method: 'GET',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      });

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`);
      }

      const data = await response.json();
      
      if (data.success && data.html) {
        // Update the content with new filtered data
        this.contentTarget.innerHTML = data.html;
        console.log('✅ Platform Insights: Updated with new data');
      } else {
        console.warn('⚠️ Platform Insights: Invalid response format:', data);
      }
      
    } catch (error) {
      console.error('❌ Platform Insights: Failed to refresh data:', error);
      // Optionally show error state in UI
    }
  }

  // Manual refresh method (can be called by refresh button)
  refresh() {
    this.refreshData();
  }
}