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
    demoSummary: Object
  }

  connect() {
    console.log('ViewsChart controller connected');
    console.log('Demo metrics value:', this.demoMetricsValue);
    console.log('Demo summary value:', this.demoSummaryValue);
    console.log('Has demo metrics:', this.hasDemoMetricsValue);
    console.log('Demo metrics length:', this.demoMetricsValue?.length);
    console.log('Demo metrics sample:', this.demoMetricsValue?.slice(0, 3));
    
    // Initialize React root
    this.initReactRoot();
    
    // If we have demo data provided, use it instead of making API calls
    if (this.hasDemoMetricsValue && this.demoMetricsValue.length > 0) {
      console.log('✅ Using demo data for chart - bypassing API calls');
      console.log('📊 Demo chart data:', { metrics: this.demoMetricsValue, summary: this.demoSummaryValue });
      this.renderChart({ metrics: this.demoMetricsValue, summary: this.demoSummaryValue || {} });
      this.dispatchSummary(this.demoSummaryValue || {});
    } else {
      console.log('❌ No demo data available - loading real data for chart');
      console.log('Reasons: hasDemoMetrics =', this.hasDemoMetricsValue, ', length =', this.demoMetricsValue?.length);
      // Initial empty render and load real data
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
    
    const dataUrl = this.hasDataEndpointValue ? this.dataEndpointValue : "/api/v1/youtube_daily_metrics";
    
    try {
      console.log('Fetching chart data from:', dataUrl);
      const response = await fetch(dataUrl);
      
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`);
      }
      
      const data = await response.json();
      console.log('Chart data received:', data);
      
      if (data.success && data.metrics) {
        try {
          // Ensure metrics is always an array with proper validation
          let metrics = Array.isArray(data.metrics) ? data.metrics : [];
          
          // Validate and clean metrics data
          metrics = metrics.filter(metric => {
            return metric && 
                   (metric.date || metric.analytics_date) && 
                   typeof (metric.views || metric.total_views) === 'number';
          }).map(metric => ({
            date: metric.date || metric.analytics_date,
            views: metric.views || metric.total_views || 0,
            estimated: metric.estimated || false
          }));
          
          console.log('Cleaned metrics for chart:', metrics.length, 'items');
          this.renderChart({ metrics: metrics, summary: data.summary || {} });
          this.dispatchSummary(data.summary || {});
        } catch (renderErr) {
          console.error("Failed to render chart", renderErr);
          // Graceful fallback: empty metrics message
          this.renderChart({ metrics: [], summary: {} });
        }
      } else {
        console.error('API returned error or no metrics:', data.error || 'No metrics in response');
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
      
      // Ensure React root exists
      this.initReactRoot();
      
      if (!container._reactRoot) {
        console.error('Failed to create React root for chart');
        return;
      }
      
      // Get current theme
      const theme = document.documentElement.classList.contains('dark') ? 'dark' : 'light';
      
      console.log('Rendering chart with data:', data);
      console.log('Theme:', theme);
      
      // Render the chart component
      container._reactRoot.render(React.createElement(ViewsChart, {
        metrics: data.metrics || [],
        summary: data.summary || {},
        theme: theme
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

  disconnect() {
    try {
      if (this.element._reactRoot) {
        // Use the correct React 18+ method
        this.element._reactRoot.unmount();
        this.element._reactRoot = null;
      }
    } catch (error) {
      console.error('Error during disconnect:', error);
    }
  }
} 