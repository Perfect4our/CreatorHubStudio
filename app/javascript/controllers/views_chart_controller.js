import { Controller } from "@hotwired/stimulus";

// Lazy-import React libs only when controller connects
export default class extends Controller {
  static values = {
    dataEndpoint: String,
    refreshEndpoint: String,
  }

  async connect() {
    try {
      const React = await import("react");
      const ReactDOM = await import("react-dom");
      const ViewsChart = (await import("components/ViewsChart.jsx")).default;

      const theme = document.documentElement.dataset.theme === "dark" ? "dark" : "light";

      const root = ReactDOM.createRoot(this.element);
      root.render(
        React.createElement(ViewsChart, {
          dataEndpoint: this.dataEndpointValue || "/api/v1/youtube_daily_metrics",
          refreshEndpoint: this.refreshEndpointValue || "/api/v1/youtube_daily_metrics/refresh",
          theme,
        })
      );
    } catch (e) {
      console.error("Failed to load React ViewsChart", e);
      // fallback: show alert
      this.element.innerHTML = "<p class='text-danger'>Failed to load chart.</p>";
    }
  }
} 