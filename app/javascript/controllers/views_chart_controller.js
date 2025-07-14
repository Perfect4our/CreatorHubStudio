import { Controller } from "@hotwired/stimulus"
import React from "react";
import ReactDOM from "react-dom/client";
import ViewsChart from "components/ViewsChart";

// Connects to data-controller="views-chart"
export default class extends Controller {
  static values = {
    dataEndpoint: String,
    refreshEndpoint: String
  }

  connect() {
    this.renderChart({ metrics: [], summary: {} }); // Initial empty render
    this.loadData();
  }

  async loadData() {
    const dataUrl = this.hasDataEndpointValue ? this.dataEndpointValue : "/api/v1/youtube_daily_metrics";
    try {
      const response = await fetch(dataUrl);
      const data = await response.json();
      if (data.success) {
        this.renderChart(data);
        this.dispatchSummary(data.summary);
      }
    } catch (e) {
      console.error("Failed to load dashboard metrics", e);
    }
  }

  dispatchSummary(summary) {
    if (!summary) return;
    const event = new CustomEvent("summary-loaded", { detail: { summary } });
    window.dispatchEvent(event);
  }

  renderChart(data) {
    const container = this.element;
    if (!container) return;
    
    // Ensure we don't try to unmount a non-existent root
    if (!container._reactRoot) {
      container._reactRoot = ReactDOM.createRoot(container);
    }
    
    container._reactRoot.render(React.createElement(ViewsChart, {
      metrics: data.metrics || [],
      summary: data.summary || {},
      theme: document.documentElement.classList.contains('dark') ? 'dark' : 'light'
    }));
  }

  disconnect() {
    if (this.element._reactRoot) {
      this.element._reactRoot.unmount();
    }
  }
} 