import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["canvas"]
  static values = { 
    chartData: Object,
    chartLabels: Array,
    hasEnoughData: Boolean,
    uploadMarkers: Array
  }

  async connect() {
    console.log("Chart controller connected");

    // Show chart loading state
    this.showChartLoading();
    
    // Listen for dynamic chart updates
    this.handleChartUpdate = this.handleChartUpdate.bind(this)
    document.addEventListener('dashboard:chart-update', this.handleChartUpdate);

    try {
      // Use globally loaded Chart.js
      const Chart = window.Chart;
      if (!Chart) throw new Error("Chart.js library not found on window.Chart");
      console.log("Chart.js loaded successfully:", Chart);

      // Fetch analytics data and override Stimulus values
      try {
        const period = window.dashboardCurrentTimeWindow || '28';
        // Format period correctly for API
        const formattedPeriod = period.startsWith('last_') ? period : `last_${period}`;
        const response = await fetch(`/api/v1/analytics?period=${formattedPeriod}`, {
          method: 'GET',
          headers: {
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest'
          }
        });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        const json = await response.json();
        console.log("Fetched analytics JSON:", json);
        if (json.success && json.chart_data) {
          const chart = json.chart_data;
          this.chartLabelsValue = chart.dates || this.chartLabelsValue;
          this.chartDataValue = { total: { views: chart.metrics.views } };
          this.hasEnoughDataValue = Array.isArray(chart.metrics.views) && chart.metrics.views.length > 0;
          this.uploadMarkersValue = [];

          // Store missing dates for tooltip/message
          this.missingDates = json.missing_dates || [];
          // Show or hide warning banner
          this.updateMissingBanner();
          // Update header KPIs if provided
          if (json.current_stats) {
            this.updateHeaderStats(json.current_stats);
          }
        }
      } catch (fetchError) {
        console.error("Failed to fetch analytics data:", fetchError);
        // Show fallback chart with empty data
        this.chartDataValue = { total: { views: [] } };
        this.chartLabelsValue = [];
        this.hasEnoughDataValue = false;
      }

      // Debug logs for data flow
      console.log("📊 chartData:", this.chartDataValue);
      console.log("📅 chartLabels:", this.chartLabelsValue);
      console.log("🔌 hasEnoughData:", this.hasEnoughDataValue);
      // Warn if we have fewer days than expected
      const expected = parseInt(window.dashboardCurrentTimeWindow || '28', 10);
      const actualLabels = this.chartLabelsValue ? this.chartLabelsValue.length : 0;
      if (actualLabels < expected) {
        console.warn(`Expected ${expected} labels, but got ${actualLabels}`);
      }
      const viewsData = this.chartDataValue?.total?.views || [];
      if (viewsData.length < expected) {
        console.warn(`Expected ${expected} data points, but got ${viewsData.length}`);
      }

      // Initialize chart after slight delay
      setTimeout(() => {
        this.initializeChart(Chart);
        this.hideChartLoading();
      }, 300);

    } catch (error) {
      console.error("Failed to initialize chart controller:", error);
      this.hideChartLoading();
      this.showChartError();
    }
  }

  showChartLoading() {
    const canvas = this.canvasTarget;
    if (canvas) {
      const parent = canvas.parentElement;
      if (parent) {
        // Create loading overlay for the chart
        const loadingDiv = document.createElement('div');
        loadingDiv.className = 'chart-loading';
        loadingDiv.innerHTML = '<div class="chart-loading-spinner"></div>';
        loadingDiv.style.position = 'absolute';
        loadingDiv.style.top = '0';
        loadingDiv.style.left = '0';
        loadingDiv.style.right = '0';
        loadingDiv.style.bottom = '0';
        loadingDiv.style.zIndex = '10';
        loadingDiv.id = 'chart-loading-overlay';
        
        // Make parent relative if not already
        if (getComputedStyle(parent).position === 'static') {
          parent.style.position = 'relative';
        }
        
        parent.appendChild(loadingDiv);
        
        // Hide canvas while loading
        canvas.style.opacity = '0.3';
      }
    }
  }

  hideChartLoading() {
    const canvas = this.canvasTarget;
    if (canvas) {
      const parent = canvas.parentElement;
      if (parent) {
        const loadingOverlay = document.getElementById('chart-loading-overlay');
        if (loadingOverlay) {
          loadingOverlay.remove();
        }
        
        // Show canvas
        canvas.style.opacity = '1';
        canvas.style.transition = 'opacity 0.3s ease';
      }
    }
  }

  disconnect() {
    // Clean up chart
    if (this.chart) {
      this.chart.destroy();
      this.chart = null;
    }
    
    // Clean up event listeners
    document.removeEventListener('dashboard:chart-update', this.handleChartUpdate)
  }
  
  handleChartUpdate(event) {
    console.log("📊 Received chart update event:", event.detail)
    const metrics = event.detail.metrics
    
    if (metrics && Array.isArray(metrics)) {
      try {
        // Convert metrics to chart format
        const chartData = {
          dates: metrics.map(m => m.date),
          metrics: {
            views: metrics.map(m => m.views || 0)
          }
        }
        
        // Update chart data
        this.chartLabelsValue = chartData.dates
        this.chartDataValue = { total: { views: chartData.metrics.views } }
        this.hasEnoughDataValue = chartData.metrics.views.length > 0
        
        // Reinitialize the chart with new data
        const Chart = window.Chart
        if (Chart && this.hasCanvasTarget) {
          console.log("🔄 Updating chart with new data...")
          this.initializeChart(Chart)
        }
      } catch (error) {
        console.error("❌ Failed to update chart:", error)
      }
    }
  }

  updateMissingBanner() {
    const container = document.getElementById('dashboard-missing-banner') || this.createMissingBannerContainer();

    if (this.missingDates && this.missingDates.length > 0) {
      container.innerHTML = `<div class="alert alert-warning d-flex align-items-center small py-2 px-3 mb-3" role="alert">
        <i class="fas fa-exclamation-triangle me-2"></i>
        <div>Analytics for ${this.missingDates.map(d => {
          const date = new Date(d);
          return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
        }).join(', ')} are not yet available. We'll update this as soon as YouTube reports it.</div>
      </div>`;
      container.style.display = 'block';
    } else {
      container.style.display = 'none';
    }
  }

  createMissingBannerContainer() {
    const div = document.createElement('div');
    div.id = 'dashboard-missing-banner';
    const chartSection = this.element.closest('.card-body');
    if (chartSection && chartSection.parentElement) {
      chartSection.parentElement.insertBefore(div, chartSection);
    } else {
      document.body.prepend(div);
    }
    return div;
  }

  updateHeaderStats(stats) {
    const formatLargeNumber = (num) => {
      if (num == null) return '0';
      if (num >= 1_000_000) return (num / 1_000_000).toFixed(1) + 'M';
      if (num >= 1_000) return (num / 1_000).toFixed(1) + 'K';
      return num.toLocaleString();
    };

    const viewsEl = document.querySelector('[data-stat="views"]');
    const subsEl = document.querySelector('[data-stat="followers"]');
    const revenueEl = document.querySelector('[data-stat="revenue"]');
    const totalViewsSpan = document.getElementById('total-views');

    if (viewsEl) viewsEl.textContent = formatLargeNumber(stats.total_views);
    if (subsEl) subsEl.textContent = formatLargeNumber(stats.follower_count);
    if (revenueEl) revenueEl.textContent = `$${Number(stats.revenue || 0).toLocaleString(undefined,{minimumFractionDigits:2,maximumFractionDigits:2})}`;
    if (totalViewsSpan) totalViewsSpan.textContent = formatLargeNumber(stats.total_views);

    // Fix the label
    const labelEl = document.querySelector('.chart-label');
    if (labelEl) labelEl.textContent = 'Last 28 Days';
  }

  initializeChart(Chart) {
    const canvas = this.canvasTarget;
    if (!canvas) {
      console.warn("Chart canvas not found");
      return;
    }

    // Destroy existing chart if any
    if (this.chart) {
      this.chart.destroy();
    }

    const ctx = canvas.getContext('2d');
    if (!ctx) {
      console.warn("Could not get canvas context");
      return;
    }

    console.log("Initializing chart with data:", {
      hasData: this.hasEnoughDataValue,
      dataKeys: this.chartDataValue ? Object.keys(this.chartDataValue) : [],
      labelsCount: this.chartLabelsValue ? this.chartLabelsValue.length : 0
    });

    if (this.hasEnoughDataValue && this.chartDataValue && this.chartLabelsValue) {
      this.createDataChart(Chart, ctx);
    } else {
      this.createEmptyChart(Chart, ctx);
    }
  }

  createDataChart(Chart, ctx) {
    const datasets = [];
    const colors = ['#ee1d52', '#ff0000', '#8b3ab8', '#1da1f2', '#4267b2', '#0077b5', '#6441a5'];
    
    let colorIndex = 0;
    for (const [platform, data] of Object.entries(this.chartDataValue)) {
      const color = colors[colorIndex % colors.length];
      // Support for estimated and pending points
      // Assume data.views is an array of numbers, nulls, or objects: { value, status }
      let rawViews = data.views || [];
      let parsedViews = [];
      let segmentStyles = [];
      for (let i = 0; i < rawViews.length; i++) {
        let v = rawViews[i];
        if (v && typeof v === 'object') {
          parsedViews.push(v.value);
          segmentStyles.push(v.status);
        } else {
          parsedViews.push(v);
          segmentStyles.push(null);
        }
      }
      datasets.push({
        label: `${platform.charAt(0).toUpperCase() + platform.slice(1)} Views`,
        data: parsedViews,
        borderColor: color,
        backgroundColor: color + '20',
        tension: 0.4,
        fill: false,
        pointRadius: (ctx) => ctx.parsed.y === null ? 0 : 4,
        pointHoverRadius: (ctx) => ctx.parsed.y === null ? 0 : 8,
        spanGaps: false,
        segment: {
          borderDash: ctx => {
            // Dotted line for estimated
            const i = ctx.p0DataIndex;
            if (segmentStyles[i] === 'estimated') {
              return [6, 6];
            } else if (segmentStyles[i] === 'pending' || segmentStyles[i] === 'missing') {
              return [2, 2];
            }
            return undefined;
          },
          borderColor: ctx => {
            // Faded color for pending
            const i = ctx.p0DataIndex;
            if (segmentStyles[i] === 'pending' || segmentStyles[i] === 'missing') {
              return color + '80';
            }
            return color;
          }
        }
      });
      colorIndex++;
    }

    // Add upload markers to the chart
    const uploadMarkers = this.uploadMarkersValue || [];

    // Add upload marker dataset
    if (uploadMarkers.length > 0) {
      datasets.push({
        label: 'Uploads',
        data: uploadMarkers.map(marker => ({ x: marker.date, y: marker.views })),
        type: 'scatter',
        backgroundColor: '#ffcc00',
        borderColor: '#ffcc00',
        pointRadius: 6,
        pointHoverRadius: 10,
        showLine: false
      });
    }

    console.log("Creating chart with datasets:", datasets.length);

    const options = {
      responsive: true,
      maintainAspectRatio: false,
      interaction: {
        mode: 'index',
        intersect: false,
      },
      scales: {
        x: {
          display: true,
          title: {
            display: true,
            text: 'Date'
          }
        },
        y: {
          beginAtZero: false,
          title: {
            display: true,
            text: 'Total Views'
          },
          ticks: {
            callback: function(value) {
              if (value >= 1000000) {
                return (value / 1000000).toFixed(1) + 'M';
              } else if (value >= 1000) {
                return (value / 1000).toFixed(1) + 'K';
              }
              return value.toLocaleString();
            }
          }
        }
      },
      plugins: {
        legend: {
          position: 'bottom'
        },
        title: {
          display: true,
          text: 'Views Over Time - Real YouTube Analytics',
          font: {
            size: 16,
            weight: 'bold'
          }
        },
        tooltip: {
          callbacks: {
            label: (context) => {
              const i = context.dataIndex;
              const v = context.dataset.data[i];
              if (v === null) {
                return 'YouTube hasn\'t reported this day yet.';
              }
              let label = context.dataset.label || '';
              if (label) {
                label += ': ';
              }
              if (typeof v === 'object' && v.status === 'estimated') {
                label += `${v.value.toLocaleString()} (estimated)`;
              } else if (typeof v === 'object' && (v.status === 'pending' || v.status === 'missing')) {
                label += 'Data not yet available';
              } else {
                label += (typeof v === 'object' ? v.value : v).toLocaleString();
              }
              return label;
            }
          }
        }
      }
    };

    this.chart = new Chart(ctx, {
      type: 'line',
      data: {
        labels: this.chartLabelsValue,
        datasets: datasets
      },
      options: options
    });

    console.log("Chart created successfully");
  }

  createEmptyChart(Chart, ctx) {
    console.log("Creating empty chart (no data)");
    
    this.chart = new Chart(ctx, {
      type: 'line',
      data: {
        labels: [],
        datasets: []
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: {
            display: false
          }
        }
      }
    });
  }

  showChartError() {
    const canvas = this.canvasTarget;
    if (canvas) {
      const parent = canvas.parentElement;
      if (parent) {
        parent.innerHTML = `
          <div class="text-center py-5">
            <i class="fas fa-exclamation-triangle text-warning mb-3" style="font-size: 3rem;"></i>
            <h5 class="text-muted">Chart Loading Error</h5>
            <p class="text-muted mb-0">Unable to load Chart.js library.</p>
            <p class="text-muted">Please refresh the page to try again.</p>
          </div>
        `;
      }
    }
  }
} 