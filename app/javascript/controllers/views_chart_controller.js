import { Controller } from "@hotwired/stimulus"
import React from "react";
import ReactDOM from "react-dom/client";
import ViewsChart from "components/ViewsChart";

// Connects to data-controller="views-chart"
export default class extends Controller {
  static values = {
    dataEndpoint: String,
    refreshEndpoint: String,
    demoMetrics: Array,
    demoSummary: Object,
    channelCount: Number
  }

  connect() {
    console.log('🔌 ViewsChart controller connected');
    console.log('🔌 Demo metrics value:', this.demoMetricsValue);
    console.log('🔌 Demo summary value:', this.demoSummaryValue);
    console.log('🔌 Has demo metrics:', this.hasDemoMetricsValue);
    console.log('🔌 Demo metrics type:', typeof this.demoMetricsValue);
    console.log('🔌 Demo metrics length:', this.demoMetricsValue?.length);
    console.log('🔌 Demo metrics sample:', this.demoMetricsValue?.slice(0, 3));
    
    // Initialize React root
    this.initReactRoot();
    
    // Add event listener for time period updates
    this.handleUpdateEvent = this.handleUpdateEvent.bind(this);
    this.element.addEventListener('views-chart:updateData', this.handleUpdateEvent);
    
    // Add theme change listener
    this.handleThemeChange = this.handleThemeChange.bind(this);
    document.addEventListener('theme:changed', this.handleThemeChange);
    
    // Check if we have ANY demo data (more lenient check)
    const hasValidDemoData = this.demoMetricsValue && 
                            Array.isArray(this.demoMetricsValue) && 
                            this.demoMetricsValue.length > 0;
                            
    console.log('🔌 Has valid demo data:', hasValidDemoData);
    
    if (hasValidDemoData) {
      console.log('✅ Using demo data for chart - bypassing API calls');
      console.log('📊 Demo chart data:', { metrics: this.demoMetricsValue, summary: this.demoSummaryValue });
      this.renderChart({ metrics: this.demoMetricsValue, summary: this.demoSummaryValue || {} });
      this.dispatchSummary(this.demoSummaryValue || {});
    } else {
      console.log('❌ No valid demo data - trying to load real data');
      console.log('🔍 Debug info:', {
        hasDemoMetricsValue: this.hasDemoMetricsValue,
        demoMetricsValue: this.demoMetricsValue,
        isArray: Array.isArray(this.demoMetricsValue),
        length: this.demoMetricsValue?.length
      });
      // Try to load real data since demo data isn't available
      this.renderChart({ metrics: [], summary: {} });
      this.loadData();
    }
  }

  initReactRoot() {
    if (!this.element._reactRoot) {
      try {
        this.element._reactRoot = ReactDOM.createRoot(this.element);
      } catch (error) {
        console.error('Failed to create React root:', error);
      }
    }
  }

  async loadData() {
    // Skip fetching when demo data is available
    if (this.hasDemoMetricsValue && this.demoMetricsValue.length > 0) {
      console.log('Skipping data fetch - using demo data');
      return;
    }
    
    // Check URL parameters to determine if viewing specific channel or all channels
    const urlParams = new URLSearchParams(window.location.search);
    const channelParam = urlParams.get('channel');
    const channelCount = this.hasChannelCountValue ? this.channelCountValue : 1;
    
    // Determine API mode based on channel selection and channel count
    const isViewingSpecificChannel = channelParam && channelParam !== 'all';
    const isMultiChannel = !isViewingSpecificChannel && channelCount > 1;
    
    console.log('🎯 Channel detection:', { 
      channelParam, 
      channelCount, 
      isViewingSpecificChannel, 
      isMultiChannel 
    });
    
    const baseUrl = this.hasDataEndpointValue ? this.dataEndpointValue : "/api/v1/youtube_daily_metrics";
    let dataUrl;
    
    if (isViewingSpecificChannel) {
      // Single-channel mode with specific channel
      dataUrl = `${baseUrl}?channel=${channelParam}`;
    } else if (isMultiChannel) {
      // Multi-channel mode for all channels
      dataUrl = `${baseUrl}?multi_channel=true`;
    } else {
      // Legacy single-channel mode
      dataUrl = baseUrl;
    }
    
    try {
      console.log('Fetching chart data from:', dataUrl);
      const response = await fetch(dataUrl);
      
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`);
      }
      
      const data = await response.json();
      console.log('Chart data received:', data);
      
      if (data.success) {
        try {
          if (data.multi_channel && data.channels) {
            // Handle multi-channel data
            console.log('🎨 Processing multi-channel data:', Object.keys(data.channels).length, 'channels');
            console.log('🎨 Channels:', Object.keys(data.channels));
            
            // Transform multi-channel data and use existing renderChart method
            const multiChannelMetrics = this.transformMultiChannelData(data);
            this.renderChart({ 
              metrics: multiChannelMetrics.aggregated || [], 
              multiChannelData: multiChannelMetrics,
              summary: data.summary || {} 
            });
            this.dispatchSummary(data.summary || {});
          } else if (data.metrics) {
            // Handle single-channel data
            let metrics = Array.isArray(data.metrics) ? data.metrics : [];
            
            // Validate and clean metrics data
            metrics = metrics.filter(metric => {
              return metric && 
                     (metric.date || metric.analytics_date) && 
                     typeof (metric.views ?? metric.total_views ?? 0) === 'number';
            }).map(metric => ({
              date: metric.date || metric.analytics_date,
              views: metric.views ?? metric.total_views ?? 0,
              estimated: metric.estimated || false
            }));
            
            // Check if this is a specific channel with preserved color
            const chartData = { metrics: metrics, summary: data.summary || {} };
            
            if (data.single_channel && data.channel_color) {
              console.log('🎨 Single channel mode with preserved color:', data.channel_color.name);
              chartData.singleChannelColor = data.channel_color;
              chartData.channelId = data.channel_id;
            }
            
            console.log('Cleaned single-channel metrics for chart:', metrics.length, 'items');
            this.renderChart(chartData);
            this.dispatchSummary(data.summary || {});
          } else {
            throw new Error('No metrics or channels data found in response');
          }
        } catch (renderErr) {
          console.error("Failed to render chart", renderErr);
          // Graceful fallback: empty metrics message
          this.renderChart({ metrics: [], summary: {} });
        }
      } else {
        console.error('API returned error:', data.error || 'Unknown error');
        this.renderChart({ metrics: [], summary: {} });
      }
    } catch (e) {
      console.error("Failed to load dashboard metrics", e);
      // Show empty chart with error context
      this.renderChart({ metrics: [], summary: {} });
    }
  }

  dispatchSummary(summary) {
    try {
      if (!summary) return;
      const event = new CustomEvent("summary-loaded", { detail: { summary } });
      window.dispatchEvent(event);
    } catch (error) {
      console.error('Failed to dispatch summary event:', error);
    }
  }

  renderChart(data) {
    try {
      const container = this.element;
      if (!container) {
        console.error('Container element not found');
        return;
      }
      
      // Store data for theme changes
      this.lastRenderedData = data;
      
      // Ensure React root exists
      this.initReactRoot();
      
      if (!container._reactRoot) {
        console.error('Failed to create React root for chart');
        return;
      }
      
      // Get current theme from data-theme attribute
      const theme = document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
      
      // Ensure data has safe defaults to prevent chart errors
      const safeData = {
        metrics: Array.isArray(data?.metrics) ? data.metrics : [],
        summary: (data?.summary && typeof data.summary === 'object') ? data.summary : {},
        multiChannelData: data?.multiChannelData || null,
        singleChannelColor: data?.singleChannelColor || null,
        theme: theme
      };
      
      console.log('📊 Rendering chart with safe data:', safeData);
      console.log('📊 Theme detected:', theme);
      console.log('📊 data-theme attribute:', document.documentElement.getAttribute('data-theme'));
      console.log('📊 documentElement classes:', document.documentElement.className);
      
      // Render the chart component
      container._reactRoot.render(React.createElement(ViewsChart, {
        metrics: safeData.metrics,
        summary: safeData.summary,
        theme: safeData.theme,
        multiChannelData: safeData.multiChannelData,
        singleChannelColor: safeData.singleChannelColor
      }));
      
    } catch (error) {
      console.error('Failed to render chart:', error);
      // Try to show a basic error message
      try {
        this.element.innerHTML = `
          <div style="display: flex; align-items: center; justify-content: center; height: 300px; background-color: #f9fafb; border: 2px dashed #d1d5db; border-radius: 8px;">
            <div style="text-align: center;">
              <div style="font-size: 2rem; margin-bottom: 8px;">⚠️</div>
              <p style="color: #6b7280; font-size: 14px;">Chart rendering error</p>
              <p style="color: #9ca3af; font-size: 12px; margin-top: 4px;">Please refresh the page</p>
            </div>
          </div>
        `;
      } catch (fallbackError) {
        console.error('Even fallback rendering failed:', fallbackError);
      }
    }
  }



  transformMultiChannelData(data) {
    try {
      console.log('🔄 Transforming multi-channel data...');
      
      const channels = {};
      const channelNames = Object.keys(data.channels || {});
      
      channelNames.forEach((channelName, index) => {
        const channelData = data.channels[channelName];
        console.log(`🔄 Processing channel ${index + 1}/${channelNames.length}: ${channelName}`);
        
        channels[channelName] = {
          data: channelData.data || [],
          colors: channelData.colors || {
            name: 'Gray',
            primary: '#6b7280',
            light: '#9ca3af', 
            estimated: '#d1d5db'
          },
          subscription_id: channelData.subscription_id
        };
      });

      const result = {
        channels: channels,
        aggregated: data.aggregated_metrics || [],
        channelCount: channelNames.length
      };
      
      console.log('✅ Multi-channel data transformed:', {
        channelCount: result.channelCount,
        aggregatedLength: result.aggregated.length,
        channelNames: Object.keys(result.channels)
      });
      
      return result;
      
    } catch (error) {
      console.error('❌ Failed to transform multi-channel data:', error);
      return {
        channels: {},
        aggregated: [],
        channelCount: 0
      };
    }
  }

  disconnect() {
    try {
      // Remove event listeners
      if (this.handleUpdateEvent) {
        this.element.removeEventListener('views-chart:updateData', this.handleUpdateEvent);
      }
      if (this.handleThemeChange) {
        document.removeEventListener('theme:changed', this.handleThemeChange);
      }
      
      if (this.element._reactRoot) {
        // Use the correct React 18+ method
        this.element._reactRoot.unmount();
        this.element._reactRoot = null;
      }
    } catch (error) {
      console.error('Error during disconnect:', error);
    }
  }

  handleUpdateEvent(event) {
    console.log('📈 Received views-chart:updateData event', event.detail);
    const { chartData, period } = event.detail;
    this.updateChartData(chartData, period);
  }

  handleThemeChange(event) {
    console.log('🎨 Theme changed, re-rendering chart');
    // Re-render chart with current data but new theme
    const currentData = this.lastRenderedData || { metrics: [], summary: {} };
    this.renderChart(currentData);
  }

  // Method to update chart data from time period controller
  updateChartData(chartData, period) {
    console.log('📈 Updating chart data for period:', period, chartData)
    
    try {
      let metrics = []
      let summary = {}
      let multiChannelData = null
      
      if (chartData && typeof chartData === 'object') {
        if (chartData.type === 'multi_channel') {
          // Multi-channel data format (All Channels mode)
          console.log('🎨 Processing multi-channel data for separate lines')
          multiChannelData = this.transformMultiChannelData(chartData)
          metrics = chartData.aggregated || []
          
          // Create summary from aggregated data
          const totalViews = metrics.reduce((sum, point) => sum + (point.views || 0), 0)
          summary = {
            total_views: totalViews,
            period_label: this.getPeriodLabel(period)
          }
        } else if (Array.isArray(chartData)) {
          // Single channel or Total data format (single line)
          console.log('📊 Processing single-line data (Total or individual channel)')
          metrics = chartData
          
          const totalViews = metrics.reduce((sum, point) => sum + (point.views || 0), 0)
          summary = {
            total_views: totalViews,
            period_label: this.getPeriodLabel(period)
          }
        }
      } else if (Array.isArray(chartData)) {
        // Direct array format
        console.log('📊 Processing direct array data')
        metrics = chartData
        
        const totalViews = metrics.reduce((sum, point) => sum + (point.views || 0), 0)
        summary = {
          total_views: totalViews,
          period_label: this.getPeriodLabel(period)
        }
      }
      
      // Update the chart title
      this.updateChartTitle(period)
      
      // Re-render the chart with new data
      this.renderChart({ 
        metrics, 
        summary, 
        multiChannelData 
      })
      
      // Dispatch summary update event
      this.dispatchSummary(summary)
      
      console.log('✅ Chart updated successfully for period:', period)
      console.log('✅ Final data:', { 
        metricsCount: metrics.length, 
        hasMultiChannel: !!multiChannelData, 
        channelCount: multiChannelData ? Object.keys(multiChannelData.channels || {}).length : 0 
      })
      
    } catch (error) {
      console.error('❌ Failed to update chart data:', error)
    }
  }

  updateChartTitle(period) {
    // Find and update the chart title
    const chartTitle = this.element.closest('.card')?.querySelector('.card-header h5')
    if (chartTitle) {
      const periodLabel = this.getPeriodLabel(period)
      chartTitle.textContent = `Views Over Time (${periodLabel})`
    }
  }

  getPeriodLabel(period) {
    switch (period) {
      case '7': return 'Last 7 Days'
      case '28': return 'Last 28 Days'
      case '90': return 'Last 90 Days'
      case '365': return 'Last 365 Days'
      case '2025': return 'Year 2025'
      case '2024': return 'Year 2024'
      default: return 'Last 28 Days'
    }
  }
} 