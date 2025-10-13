import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["content", "loading"]
  static values = { 
    selectedChannel: String,
    refreshEndpoint: String
  }

  connect() {
    console.log('🎯 [PlatformInsights] Controller connected');
    console.log('🎯 [PlatformInsights] Selected channel:', this.selectedChannelValue);
    
    // Loading overlay is visible by default in HTML (matches views chart & KPI cards pattern)
    // Check if we have server-rendered content and hide loading if so
    const hasContent = this.hasContentTarget && this.contentTarget.innerHTML.trim().length > 0;
    
    console.log('🎯 [PlatformInsights] Has content:', hasContent);
    console.log('🎯 [PlatformInsights] Content length:', this.hasContentTarget ? this.contentTarget.innerHTML.trim().length : 0);
    
    if (hasContent) {
      // We have server-rendered content - hide loading with smooth fade
      console.log('✅ [PlatformInsights] Server-rendered content detected - hiding loading animation');
      this.hideLoading();
    } else {
      // No content yet - keep loading visible
      console.log('⏳ [PlatformInsights] No content yet - keeping loading animation visible');
    }
    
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
      console.log('🎯 [PlatformInsights] Refreshing data for channel:', this.selectedChannelValue);
      
      // Show loading animation while fetching (matches views chart pattern)
      this.showLoading();
      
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
        console.log('✅ [PlatformInsights] Updated with new data');
        
        // Hide loading animation after successful update (matches views chart pattern)
        this.hideLoading();
      } else {
        console.warn('⚠️ [PlatformInsights] Invalid response format:', data);
        this.hideLoading();
      }
      
    } catch (error) {
      console.error('❌ [PlatformInsights] Failed to refresh data:', error);
      this.hideLoading();
    }
  }

  // Show loading animation (matches views chart & KPI cards pattern)
  showLoading() {
    if (this.hasLoadingTarget) {
      this.loadingTarget.classList.remove('d-none');
      console.log('⏳ [PlatformInsights] Loading overlay shown - covering entire card');
    }
  }

  // Hide loading animation with delay (matches views chart & KPI cards pattern - 300ms delay for smooth fade)
  hideLoading() {
    if (this.hasLoadingTarget) {
      // Small delay to ensure animation is visible and smooth (like views chart & KPI cards)
      setTimeout(() => {
        this.loadingTarget.classList.add('d-none');
        console.log('✅ [PlatformInsights] Loading overlay hidden - revealing platform data');
      }, 300);
    }
  }

  // Manual refresh method (can be called by refresh button)
  refresh() {
    this.refreshData();
  }
}