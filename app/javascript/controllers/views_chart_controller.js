/**
 * ViewsChart Stimulus Controller - Pure Chart.js Implementation
 * Handles YouTube analytics chart rendering with direct Chart.js integration
 * Refactored for simplicity, reliability, and performance
 */

import { Controller } from "@hotwired/stimulus"

// Chart.js is loaded globally via CDN - no import needed

export default class extends Controller {
  static targets = ["loading", "canvas"]
  static values = {
    dataEndpoint: String,
    refreshEndpoint: String
  }

  connect() {
    console.log('🔌 [ViewsChart] Pure Chart.js controller connected')
    window.__paintProbeLog && window.__paintProbeLog.push({ at: `${performance.now().toFixed(1)}ms`, event: "stimulus-connect", ctrl: "views_chart", theme: document.documentElement.getAttribute("data-theme") });
    
    // Initialize properties
    this.chartInstance = null
    this.backgroundPollInterval = null
    this.dataStatusPollInterval = null
    this.lastRenderedData = null
    this.visibilityWatcher = null
    
    // Add event listeners
    this.boundHandleUpdateEvent = this.handleUpdateEvent.bind(this)
    this.boundHandleThemeChange = this.handleThemeChange.bind(this)
    
    this.element.addEventListener('views-chart:updateData', this.boundHandleUpdateEvent)
    document.addEventListener('theme:changed', this.boundHandleThemeChange)
    window.addEventListener('charts:refresh', this.boundHandleUpdateEvent)
    
    // Check for loading parameter from OAuth callback
    this.checkForLoadingState()
    
    // Initialize chart
    this.initializeChart()
    
    // Make controller easily accessible for debugging
    this.element.viewsChartController = this
  }

  disconnect() {
    console.log('🔌 [ViewsChart] Controller disconnecting - cleaning up...')
    
    // Clean up chart instance
    this.destroyChart()
    
    // Hide any active loaders
    this.hideCircleLoader()
    
    // Clear intervals
    if (this.backgroundPollInterval) {
      clearInterval(this.backgroundPollInterval)
      this.backgroundPollInterval = null
    }
    
    if (this.dataStatusPollInterval) {
      clearInterval(this.dataStatusPollInterval)
      this.dataStatusPollInterval = null
    }
    
    // Remove event listeners
    if (this.boundHandleUpdateEvent) {
      this.element.removeEventListener('views-chart:updateData', this.boundHandleUpdateEvent)
      window.removeEventListener('charts:refresh', this.boundHandleUpdateEvent)
    }
    if (this.boundHandleThemeChange) {
      document.removeEventListener('theme:changed', this.boundHandleThemeChange)
    }
    
    // Stop visibility monitoring
    this.stopVisibilityMonitor()
    
    console.log('✅ [ViewsChart] Controller cleanup complete')
  }

  // Check for loading parameter from OAuth callback
  checkForLoadingState() {
    const urlParams = new URLSearchParams(window.location.search)
    const statusParam = urlParams.get('status')
    const loadingParam = urlParams.get('loading') // Legacy support
    
    if (statusParam === 'loading_youtube' || loadingParam === 'youtube') {
      console.log('🔄 [ViewsChart] OAuth loading state detected - showing circle loader')
      this.showCircleLoader()
      
      // Use the improved polling method for OAuth
      this.pollForData()
    } else {
      console.log('🔄 [ViewsChart] Normal page load - will wait for real data before rendering')
      // Normal initialization - load chart data but wait for real data
      // The showLoading() in initializeChart() + zero-data check in loadChartData() handles this
      this.loadChartData()
    }
  }

  // Improved polling for data readiness (replaces startDataStatusPolling)
  pollForData() {
    const maxAttempts = 60; // 2 minutes
    let attempts = 0;
    
    const check = async () => {
      try {
        console.log(`🔍 [ViewsChart] Polling for data (attempt ${attempts + 1}/${maxAttempts})`)
        const response = await fetch('/api/realtime/data_status', {
          method: 'GET',
          credentials: 'same-origin',
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'X-Requested-With': 'XMLHttpRequest'
          }
        })
        
        if (!response.ok) {
          throw new Error(`HTTP ${response.status}: ${response.statusText}`)
        }
        
        const status = await response.json()
        console.log('📊 [ViewsChart] Data status:', status)
        
        // Stop on EITHER ready OR has_data (extra safety)
        if (status.ready === true || status.has_data === true) {
          // Data is ready, load the chart
          console.log('✅ [ViewsChart] Data is ready (ready=' + status.ready + ', has_data=' + status.has_data + ') - loading chart')
          this.hideCircleLoader()
          this.clearLoadingParameter()
          this.loadChartData(true) // Force refresh
        } else if (attempts < maxAttempts) {
          attempts++;
          setTimeout(check, 2000); // Check again in 2 seconds
        } else {
          console.error('⏰ [ViewsChart] Data loading timeout after 2 minutes')
          this.hideCircleLoader()
          this.clearLoadingParameter()
          this.showError('Data loading timeout - please refresh the page')
        }
      } catch (error) {
        console.error('❌ [ViewsChart] Polling failed:', error)
        if (attempts < maxAttempts) {
          attempts++;
          setTimeout(check, 2000); // Retry on error
        } else {
          this.hideCircleLoader()
          this.clearLoadingParameter()
          this.showError('Failed to load data - please refresh the page')
        }
      }
    };
    
    check(); // Start polling immediately
  }

  // Poll data status endpoint to check when data is ready
  startDataStatusPolling() {
    console.log('📡 [ViewsChart] Starting data status polling...')
    
    // Clear any existing interval
    if (this.dataStatusPollInterval) {
      clearInterval(this.dataStatusPollInterval)
    }
    
    // Poll every 2 seconds for data readiness
    this.dataStatusPollInterval = setInterval(async () => {
      try {
        const response = await fetch('/api/realtime/data_status', {
          method: 'GET',
          credentials: 'same-origin',
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'X-Requested-With': 'XMLHttpRequest'
          }
        })
        
        if (response.ok) {
          const status = await response.json()
          console.log('📊 [ViewsChart] Data status:', status)
          
          // Stop on EITHER ready OR has_data (extra safety)
          if (status.ready === true || status.has_data === true) {
            console.log('✅ [ViewsChart] Data is ready (ready=' + status.ready + ', has_data=' + status.has_data + ') - stopping status polling and loading chart')
            
            // Stop polling
            clearInterval(this.dataStatusPollInterval)
            this.dataStatusPollInterval = null
            
            // Hide circle loader
            this.hideCircleLoader()
            
            // Remove loading parameter from URL
            this.clearLoadingParameter()
            
            // Load chart data now that it's ready
            this.loadChartData(true) // Force refresh
          }
        }
      } catch (error) {
        console.warn('⚠️ [ViewsChart] Data status polling error:', error)
      }
    }, 2000) // Check every 2 seconds
    
    // Stop polling after 5 minutes to prevent infinite polling
    setTimeout(() => {
      if (this.dataStatusPollInterval) {
        console.log('⏰ [ViewsChart] Data status polling timeout - stopping after 5 minutes')
        clearInterval(this.dataStatusPollInterval)
        this.dataStatusPollInterval = null
        this.hideCircleLoader()
        this.clearLoadingParameter()
        this.loadChartData(true) // Try loading anyway
      }
    }, 5 * 60 * 1000) // 5 minutes
  }

  // Remove loading parameter from URL
  clearLoadingParameter() {
    const urlParams = new URLSearchParams(window.location.search)
    let parameterCleared = false
    
    if (urlParams.has('status')) {
      urlParams.delete('status')
      parameterCleared = true
    }
    if (urlParams.has('loading')) {
      urlParams.delete('loading')
      parameterCleared = true
    }
    
    if (parameterCleared) {
      const newUrl = window.location.pathname + (urlParams.toString() ? '?' + urlParams.toString() : '')
      window.history.replaceState({}, '', newUrl)
      console.log('🧹 [ViewsChart] Cleared loading parameters from URL')
    }
  }

  // Poll for data readiness with timeout-based approach
  async pollForDataReady() {
    const maxAttempts = 60; // 2 minutes
    let attempts = 0;
    
    const check = async () => {
      try {
        const response = await fetch('/api/realtime/data_status', {
          method: 'GET',
          credentials: 'same-origin',
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'X-Requested-With': 'XMLHttpRequest'
          }
        });
        
        if (!response.ok) {
          throw new Error(`HTTP ${response.status}: ${response.statusText}`);
        }
        
        const status = await response.json();
        console.log(`📊 [ViewsChart] Data ready check (attempt ${attempts + 1}/${maxAttempts}):`, status);
        
        // Stop on EITHER ready OR has_data (extra safety)
        if (status.ready === true || status.has_data === true) {
          console.log('✅ [ViewsChart] Data is ready (ready=' + status.ready + ', has_data=' + status.has_data + ') - loading chart');
          this.loadChartData(); // Existing method
        } else if (attempts < maxAttempts) {
          attempts++;
          setTimeout(check, 2000); // Check again in 2 seconds
        } else {
          console.error('⏰ [ViewsChart] Data loading timeout after 2 minutes');
          this.showError('Data loading timeout');
        }
      } catch (error) {
        console.error('❌ [ViewsChart] Error checking data status:', error);
        if (attempts < maxAttempts) {
          attempts++;
          setTimeout(check, 2000); // Retry on error
        } else {
          this.showError('Data loading timeout');
        }
      }
    };
    
    check();
  }

  // Initialize the chart system
  initializeChart() {
    console.log('🚀 [ViewsChart] Starting chart initialization...')
    
    if (!this.hasCanvasTarget) {
      console.error('❌ [ViewsChart] Canvas target not available')
      return
    }
    
    // Check if Chart.js is loaded (from CDN)
    if (typeof Chart === 'undefined') {
      console.warn('⚠️ [ViewsChart] Chart.js not yet loaded, retrying...')
      // Retry after a short delay
      setTimeout(() => this.initializeChart(), 100)
      return
    }
    
    console.log('✅ [ViewsChart] Chart.js is available')
    
    // Always start with loading state visible until real data arrives
    this.showLoading()
    
    // ALWAYS create placeholder chart first - ensures consistent destroy→rebuild behavior
    console.log('📊 [ViewsChart] Creating initial placeholder chart for consistent destroy→rebuild behavior')
    const emptyData = {
      metrics: [],
      summary: { total_views: 0, avg_daily_views: 0, period_days: 28 }
    }
    this.renderChart(emptyData)
    this.showLoading() // Re-show loading over the placeholder chart
    
    // Start background monitoring (for existing data updates)
    this.startBackgroundMonitoring()
    
    // Safety timeout: hide loading after 5 minutes if something goes wrong
    setTimeout(() => {
      if (this.hasLoadingTarget && !this.loadingTarget.classList.contains('d-none')) {
        console.warn('⏰ [ViewsChart] Loading timeout reached - forcing chart render')
        this.loadChartData(true) // Force render even with zero data
      }
    }, 5 * 60 * 1000)
    
    // Check loading state handles the rest of initialization
    // (either shows loader + polls, or loads data immediately)
  }

  // Load chart data from API
  async loadChartData(forceRefresh = false) {
    try {
      console.log('📡 [ViewsChart] Fetching chart data...')
      
      const endpoint = this.dataEndpointValue || '/api/realtime/charts'
      const response = await fetch(`${endpoint}?t=${Date.now()}`, {
        method: 'GET',
        credentials: 'same-origin',
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })
      
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const result = await response.json()
      console.log('📊 [ViewsChart] Data received:', {
        success: result.success,
        hasData: !!result.data,
        metricsCount: result.data?.metrics?.length || 0
      })
      
      if (result.success && result.data) {
        // Check if we have meaningful data (not all zeros)
        const totalViews = result.data.summary?.total_views || 0
        const hasRealData = totalViews > 0 || (result.data.metrics && result.data.metrics.some(m => m.views > 0))
        
        // Check if we have real data worth showing
        if (!hasRealData && !forceRefresh) {
          console.log('⏳ [ViewsChart] Data is all zeros - keeping loading animation visible until real data arrives')
          console.log('🔄 [ViewsChart] Placeholder chart already exists - waiting for background jobs to bring real data')
          // Keep loading state visible, background monitoring will retry with real data
          return
        }
        
        // We have real data - proceed with rendering
        console.log('✅ [ViewsChart] Real data detected - rendering chart and hiding loading')
        
        // Check if data has actually changed
        if (!forceRefresh && this.hasDataChanged(result.data)) {
          console.log('🔄 [ViewsChart] Data changed - re-rendering chart')
          this.renderChart(result.data)
        } else if (!forceRefresh && !this.hasDataChanged(result.data)) {
          console.log('✅ [ViewsChart] Data unchanged - keeping existing chart')
          // Don't touch the chart at all - it's already perfect
          } else {
          // Force refresh case (initial load with real data)
          this.renderChart(result.data)
        }
        
        // Only hide loading when we have real data and chart is rendered
        this.hideLoading()
      } else {
        throw new Error(result.error || 'No data received')
      }
      
    } catch (error) {
      console.error('❌ [ViewsChart] Failed to load chart data:', error)
      this.showError(error.message)
    }
  }

  // Check if chart data has actually changed
  hasDataChanged(newData) {
    if (!this.lastRenderedData || !newData) {
      return true // First load or no data
    }

    // Compare metrics count
    const oldMetrics = this.lastRenderedData.metrics || []
    const newMetrics = newData.metrics || []
    
    if (oldMetrics.length !== newMetrics.length) {
      return true
    }

    // Compare total views
    if (this.lastRenderedData.total_views !== newData.total_views) {
      return true
    }

    // Compare each metric's views (deep comparison)
    for (let i = 0; i < oldMetrics.length; i++) {
      if (oldMetrics[i].views !== newMetrics[i].views || 
          oldMetrics[i].date !== newMetrics[i].date) {
        return true
      }
    }

    return false // Data is identical
  }

  // Render chart with Chart.js
  renderChart(data) {
    console.log('📊 [ViewsChart] Rendering chart...')
    
    if (!this.hasCanvasTarget) {
      console.error('❌ [ViewsChart] Canvas target not available for rendering')
      return
    }
    
    try {
      // Store data for theme updates
      this.lastRenderedData = data
      
      // Prepare chart data
      const chartData = this.transformDataForChart(data)
      console.log('📊 [ViewsChart] Chart data prepared:', {
        labels: chartData.labels.length,
        datasets: chartData.datasets.length,
        totalViews: chartData.datasets[0]?.data?.reduce((sum, val) => sum + val, 0) || 0
      })
      
      // Always destroy existing chart before creating new one
      // This happens for BOTH OAuth and page refresh when real data arrives
      console.log('🗑️ [ViewsChart] Destroying existing chart before creating new one')
      console.log('🎯 [ViewsChart] This ensures consistent destroy→rebuild behavior for all scenarios')
      this.destroyChart()
      
      // Create new chart with fresh data
      console.log('🎨 [ViewsChart] Creating new chart instance')
      this.createChart(chartData)
      
      // Calculate and dispatch total views to KPI cards
      const totalViews = data.summary?.total_views || 
                        data.metrics?.reduce((sum, m) => sum + (m.views || 0), 0) || 0
      
      if (totalViews > 0) {
        console.log('📊 [ViewsChart] Dispatching KPI update with total views:', totalViews)
        const kpiContainer = document.querySelector('[data-controller*="realtime-kpi"]')
        if (kpiContainer) {
          kpiContainer.dispatchEvent(new CustomEvent('kpi:update', {
            detail: {
              views: totalViews,
              watch_hours: data.summary?.total_watch_hours,
              subs: data.summary?.total_subs,
              revenue: data.summary?.total_revenue
            },
            bubbles: true
          }))
        }
      }
      
    } catch (error) {
      console.error('❌ [ViewsChart] Failed to render chart:', error)
      this.showError('Failed to render chart')
    }
  }

  // Transform API data to Chart.js format
  transformDataForChart(data) {
    if (!data || !data.metrics || !Array.isArray(data.metrics)) {
      return {
        labels: [],
        datasets: [{
          label: 'Views',
          data: [],
          borderColor: '#2563eb',
          backgroundColor: 'rgba(37, 99, 235, 0.1)',
          fill: true,
          tension: 0.1
        }]
      }
    }
    
    // Sort metrics by date
    const sortedMetrics = [...data.metrics].sort((a, b) => new Date(a.date) - new Date(b.date))
    
    // Log sample data to verify estimated flag is coming through
    console.log('📊 [ViewsChart] Sample metrics data:', sortedMetrics.slice(-5).map(m => ({
      date: m.date,
      views: m.views,
      estimated: m.estimated
    })))
    
    // Extract labels
    const labels = sortedMetrics.map(metric => {
      const date = new Date(metric.date)
      return date.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
    })
    
    // Get theme-aware colors
    const theme = this.getCurrentTheme()
    const colors = this.getThemeColors(theme)
    
    // Separate real and estimated data for different visual treatment
    const realData = []
    const estimatedData = []
    
    sortedMetrics.forEach((metric, index) => {
      const views = metric.views || 0
      // Robust check: ensure estimated is explicitly true (not just truthy)
      const isEstimated = metric.estimated === true
      
      if (isEstimated) {
        // Estimated data point
        realData.push(null) // Gap in real data line
        estimatedData.push(views)
      } else {
        // Real data point
        realData.push(views)
        estimatedData.push(null) // Gap in estimated data line
      }
    })
    
    // Check if we have any estimated data
    const hasEstimatedData = estimatedData.some(val => val !== null)
    
    // Log estimated data detection
    const estimatedCount = estimatedData.filter(val => val !== null).length
    const realCount = realData.filter(val => val !== null).length
    const totalCount = sortedMetrics.length
    
    console.log(`📊 [ViewsChart] Data breakdown: ${realCount} real + ${estimatedCount} estimated = ${totalCount} total`)
    
    if (hasEstimatedData) {
      console.log(`✨ [ViewsChart] ESTIMATED DATA DETECTED - Will render dashed line for ${estimatedCount} points`)
    } else {
      console.log(`✓ [ViewsChart] All data is real (no estimates)`)
    }
    
    const datasets = [{
      label: 'Views',
      data: realData,
      borderColor: colors.line,
      // backgroundColor and fill will be set dynamically in createChart()
      tension: 0.1,
      pointBackgroundColor: colors.line,
      pointBorderColor: colors.line,
      pointHoverBackgroundColor: colors.line,
      pointHoverBorderColor: colors.line,
      pointRadius: 0, // Hide points - only show lines
      pointHoverRadius: 0, // No hover effect on points
      borderWidth: 2,
      spanGaps: false // Don't connect through null values
    }]
    
    // Add estimated data as a separate dataset with dashed line
    if (hasEstimatedData) {
      // Find the transition point between real and estimated data
      // Copy the last real value to the first estimated position for smooth line connection
      const transitionIndex = realData.findIndex((val, idx) => val !== null && estimatedData[idx + 1] !== null)
      
      if (transitionIndex >= 0 && transitionIndex < realData.length - 1) {
        // Add transition point value for smooth line connection
        estimatedData[transitionIndex] = realData[transitionIndex]
      }
      
      datasets.push({
        label: 'Estimated Views',
        data: estimatedData,
        borderColor: colors.line2, // Use secondary color (cyan/green)
        // backgroundColor and fill will be set dynamically in createChart()
        tension: 0.1,
        pointBackgroundColor: colors.line2,
        pointBorderColor: colors.line2,
        pointHoverBackgroundColor: colors.line2,
        pointHoverBorderColor: colors.line2,
        pointRadius: 0, // Hide points - only show lines
        pointHoverRadius: 0, // No hover effect on points
        borderWidth: 2,
        borderDash: [5, 5], // Dashed line for estimates
        spanGaps: false
      })
      
      console.log('🔗 [ViewsChart] Transition point at index:', transitionIndex)
    }
    
    return {
      labels: labels,
      datasets: datasets
    }
  }

  // Create Chart.js instance
  createChart(chartData) {
    // Ensure Chart.js is available (loaded via CDN)
    if (typeof Chart === 'undefined') {
      console.error('❌ [ViewsChart] Chart.js not loaded - cannot create chart')
      this.showError('Chart library not available')
      return
    }
    
    const canvas = this.canvasTarget
    const ctx = canvas.getContext('2d')
    
    const theme = this.getCurrentTheme()
    const colors = this.getThemeColors(theme)
    
    // YouTube Studio-style crosshair plugin - vertical line stops at tooltip box
    const crosshairPlugin = {
      id: 'crosshairPlugin',
      afterDraw: (chart) => {
        if (chart.tooltip?._active?.length) {
          const ctx = chart.ctx
          const activePoints = chart.tooltip._active
          const tooltip = chart.tooltip
          
          // Get x position from first active point
          const x = activePoints[0].element.x
          const bottomY = chart.scales.y.bottom
          
          // Calculate where the vertical line should stop (at bottom of tooltip)
          // Tooltip position: tooltip.y is the top of the tooltip box
          // We want the line to stop at the bottom of the tooltip
          const tooltipBottom = tooltip.y + tooltip.height
          
          // Save context
          ctx.save()
          
          // Draw vertical crosshair line from bottom to tooltip (YouTube Studio style)
          ctx.beginPath()
          ctx.moveTo(x, tooltipBottom)
          ctx.lineTo(x, bottomY)
          ctx.lineWidth = 1
          ctx.strokeStyle = theme === 'dark' ? 'rgba(248, 248, 242, 0.3)' : 'rgba(55, 65, 81, 0.3)'
          ctx.stroke()
          
          // Draw dots for each active dataset (handles both real and estimated data)
          activePoints.forEach((point) => {
            const y = point.element.y
            const datasetIndex = point.datasetIndex
            const dataset = chart.data.datasets[datasetIndex]
            
            // Skip if data point is null (gap in line)
            if (dataset.data[point.index] === null) return
            
            // Determine dot color based on dataset (real vs estimated)
            const dotColor = dataset.label === 'Estimated Views' ? colors.line2 : colors.line
            
            // Draw dot with border (YouTube Studio style)
            ctx.beginPath()
            ctx.arc(x, y, 5, 0, 2 * Math.PI)
            ctx.fillStyle = dotColor
            ctx.fill()
            ctx.lineWidth = 2
            ctx.strokeStyle = theme === 'dark' ? '#1a1a1c' : '#ffffff'
            ctx.stroke()
          })
          
          // Restore context
          ctx.restore()
        }
      }
    }
    
    // Log canvas dimensions to verify
    console.log('🖼️ [ViewsChart] Canvas dimensions:', {
      width: canvas.width,
      height: canvas.height,
      offsetWidth: canvas.offsetWidth,
      offsetHeight: canvas.offsetHeight
    })
    
    // Create gradient glow effect: 50% opacity at top, fading to 0% at bottom
    // Increased opacity for smoother blending where glows overlap
    const createGlowGradient = (color) => {
      const height = canvas.offsetHeight || 400
      const gradient = ctx.createLinearGradient(0, 0, 0, height)
      
      // Clean gradient: 50% → 0% for smooth glow and natural blending
      if (color.includes('#BD93F9')) {
        // Purple glow for real views (dark mode)
        gradient.addColorStop(0, 'rgba(189, 147, 249, 0.5)')
        gradient.addColorStop(1, 'rgba(189, 147, 249, 0)')
      } else if (color.includes('#8BE9FD')) {
        // Cyan glow for estimated views (dark mode)
        gradient.addColorStop(0, 'rgba(139, 233, 253, 0.5)')
        gradient.addColorStop(1, 'rgba(139, 233, 253, 0)')
      } else if (color.includes('#2563eb')) {
        // Blue glow for real views (light mode)
        gradient.addColorStop(0, 'rgba(37, 99, 235, 0.5)')
        gradient.addColorStop(1, 'rgba(37, 99, 235, 0)')
      } else if (color.includes('#10b981')) {
        // Green glow for estimated views (light mode)
        gradient.addColorStop(0, 'rgba(16, 185, 129, 0.5)')
        gradient.addColorStop(1, 'rgba(16, 185, 129, 0)')
      } else {
        // Fallback: blue glow
        gradient.addColorStop(0, 'rgba(37, 99, 235, 0.5)')
        gradient.addColorStop(1, 'rgba(37, 99, 235, 0)')
      }
      
      return gradient
    }
    
    // Apply glow gradients to datasets with 'origin' fill
    // CRITICAL: fill: 'origin' prevents sharp edges where datasets meet
    chartData.datasets.forEach((dataset, index) => {
      if (dataset.label === 'Views') {
        dataset.backgroundColor = createGlowGradient(colors.line)
        dataset.fill = 'origin' // Fill to zero baseline for smooth blending
        console.log('🎨 [ViewsChart] Applied glow gradient to Views dataset (fill: origin)')
      } else if (dataset.label === 'Estimated Views') {
        dataset.backgroundColor = createGlowGradient(colors.line2)
        dataset.fill = 'origin' // Fill to zero baseline for smooth blending
        console.log('🎨 [ViewsChart] Applied glow gradient to Estimated Views dataset (fill: origin)')
      }
    })
    
    // No blend plugin needed - natural transparency blending is cleaner
    const blendPlugin = null
    
    console.log('📊 [ViewsChart] Final datasets config:', chartData.datasets.map(d => ({
      label: d.label,
      fill: d.fill,
      hasBackgroundColor: !!d.backgroundColor,
      dataPoints: d.data.filter(v => v !== null).length
    })))
    
    // 🐛 DEBUG: Chart configuration inspection
    const chartOptions = this.getChartOptions(colors)
    console.log('🔍 [DEBUG] Chart config:', {
      hasCanvas: !!this.canvasTarget,
      canvasDimensions: `${canvas.offsetWidth}x${canvas.offsetHeight}`,
      canvasId: canvas.id,
      dataLabels: chartData.labels?.length || 0,
      dataPoints: chartData.datasets?.[0]?.data?.length || 0,
      sampleLabels: chartData.labels?.slice(0, 3),
      sampleData: chartData.datasets?.[0]?.data?.slice(0, 3),
      hasScalesConfig: !!chartOptions.scales,
      scalesKeys: Object.keys(chartOptions.scales || {}),
      xAxisDisplay: chartOptions.scales?.x?.display,
      yAxisDisplay: chartOptions.scales?.y?.display,
      xAxisTicks: !!chartOptions.scales?.x?.ticks,
      yAxisTicks: !!chartOptions.scales?.y?.ticks,
      xTicksColor: chartOptions.scales?.x?.ticks?.color,
      yTicksColor: chartOptions.scales?.y?.ticks?.color,
      gridConfig: {
        xGrid: chartOptions.scales?.x?.grid?.display,
        yGrid: chartOptions.scales?.y?.grid?.display,
        xGridColor: chartOptions.scales?.x?.grid?.color,
        yGridColor: chartOptions.scales?.y?.grid?.color
      },
      colors: colors
    })
    
    // 🐛 DEBUG: Check for conflicting charts
    const existingCharts = Chart.instances || []
    console.log('🔍 [DEBUG] Existing Chart.js instances:', existingCharts.length)
    if (existingCharts.length > 0) {
      console.warn('⚠️ [WARNING] Multiple Chart.js instances detected - this may cause conflicts')
    }
    
    // Create chart instance with forced axis visibility and crosshair plugin
    // Natural glow blending happens through transparency - no plugin needed
    this.chartInstance = new Chart(ctx, {
      type: 'line',
      data: chartData,
      options: chartOptions,
      plugins: [crosshairPlugin]
    })
    
    console.log('✅ [ViewsChart] Chart.js instance created successfully')
    
    // 🐛 DEBUG: Verify chart was created with proper scales
    setTimeout(() => {
      if (this.chartInstance) {
        console.log('🔍 [DEBUG] Post-creation chart verification:', {
          chartId: this.chartInstance.id,
          hasScales: !!this.chartInstance.scales,
          scaleIds: Object.keys(this.chartInstance.scales || {}),
          xScale: this.chartInstance.scales?.x ? {
            display: this.chartInstance.scales.x.options.display,
            ticksDisplay: this.chartInstance.scales.x.options.ticks?.display
          } : 'missing',
          yScale: this.chartInstance.scales?.y ? {
            display: this.chartInstance.scales.y.options.display,
            ticksDisplay: this.chartInstance.scales.y.options.ticks?.display
          } : 'missing',
          canvasVisible: this.canvasTarget.offsetWidth > 0 && this.canvasTarget.offsetHeight > 0
        })
      }
    }, 100)
    
    // Start monitoring for visibility issues after chart creation
    this.startVisibilityMonitor()
  }

  // Destroy existing chart
  destroyChart() {
    if (this.chartInstance) {
      const stackTrace = new Error().stack
      console.log('🗑️ [ViewsChart] Destroying existing chart (placeholder or previous chart)')
      console.log('📍 [DESTROY-CONTEXT]', {
        timestamp: new Date().toISOString(),
        hasData: !!this.lastRenderedData,
        chartId: this.chartInstance.id,
        chartType: this.lastRenderedData?.summary?.total_views > 0 ? 'real_data_chart' : 'placeholder_chart',
        reason: 'Replacing with updated chart',
        stackTrace: stackTrace?.split('\n').slice(0, 3).join('\n') // First 3 lines only
      })
      this.chartInstance.destroy()
      this.chartInstance = null
      console.log('✅ [ViewsChart] Chart destruction complete - ready for new chart')
    } else {
      console.log('ℹ️ [ViewsChart] No existing chart to destroy')
    }
  }

  // Get current theme
  getCurrentTheme() {
    return document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light'
  }

  // Get theme-aware colors - Dracula palette for dark mode
  getThemeColors(theme) {
    const isDark = theme === 'dark'
    
    // Dracula palette colors for dark mode, clean light mode colors
    const colors = {
      text: isDark ? '#F8F8F2' : '#374151',        // Dracula Foreground
      grid: isDark ? '#2E3040' : '#e5e7eb',        // Dracula subtle border
      line: isDark ? '#BD93F9' : '#2563eb',        // Dracula Purple (primary line)
      line2: isDark ? '#8BE9FD' : '#10b981',       // Dracula Cyan (secondary series)
      line3: isDark ? '#50FA7B' : '#f59e0b',       // Dracula Green (tertiary series)
      fill: isDark ? 'rgba(189, 147, 249, 0.15)' : 'rgba(37, 99, 235, 0.1)', // Purple with alpha
      tooltipBg: isDark ? '#2F3244' : 'rgba(255, 255, 255, 0.95)', // Dracula elevated
      tooltipBorder: isDark ? '#44475A' : '#e5e7eb' // Dracula Current Line
    }
    
    // Safety: Ensure colors are never undefined/null
    colors.text = colors.text || '#374151'
    colors.grid = colors.grid || '#e5e7eb'
    colors.line = colors.line || '#2563eb'
    colors.fill = colors.fill || 'rgba(37, 99, 235, 0.1)'
    colors.tooltipBg = colors.tooltipBg || 'rgba(255, 255, 255, 0.95)'
    colors.tooltipBorder = colors.tooltipBorder || '#e5e7eb'
    
    console.log('🎨 [ViewsChart] Dracula theme colors:', colors)
    return colors
  }

  // Get Chart.js configuration options
  getChartOptions(colors) {
    return {
      responsive: true,
      maintainAspectRatio: false,
      layout: {
        padding: {
          top: 10,
          right: 10,
          bottom: 10,
          left: 10
        }
      },
      interaction: {
        mode: 'index',
        intersect: false
      },
      plugins: {
        legend: {
          display: false, // Hide legend - cleaner look
          position: 'top',
          labels: {
            color: colors.text,
            usePointStyle: true,
            padding: 20,
            font: {
              size: 12,
              family: "'Inter', -apple-system, BlinkMacSystemFont, sans-serif"
            }
          }
        },
        tooltip: {
          enabled: true,
          position: 'average',
          yAlign: 'bottom',
          xAlign: 'center',
          backgroundColor: colors.tooltipBg,
          titleColor: colors.text,
          bodyColor: colors.text,
          borderColor: colors.tooltipBorder || colors.line,
          borderWidth: 1,
          cornerRadius: 8,
          displayColors: false,
          padding: {
            top: 12,
            right: 16,
            bottom: 12,
            left: 16
          },
          titleFont: {
            size: 12,
            weight: '500',
            family: "'Inter', -apple-system, BlinkMacSystemFont, sans-serif"
          },
          bodyFont: {
            size: 18,
            weight: '600',
            family: "'Inter', -apple-system, BlinkMacSystemFont, sans-serif"
          },
          titleMarginBottom: 4,
          bodySpacing: 0,
          caretSize: 0,
          caretPadding: 10,
          titleAlign: 'center',
          bodyAlign: 'center',
          filter: function(tooltipItem) {
            // Only show tooltip items that have actual values (not null/undefined)
            if (tooltipItem.parsed.y === null || tooltipItem.parsed.y === undefined) {
              return false
            }
            
            // Exclude estimated data at points where real data exists (transition point)
            if (tooltipItem.dataset.label === 'Estimated Views') {
              const dataIndex = tooltipItem.dataIndex
              const chart = tooltipItem.chart
              const realDataset = chart.data.datasets.find(ds => ds.label === 'Views')
              
              if (realDataset && realDataset.data[dataIndex] !== null) {
                return false
              }
            }
            
            return true
          },
          callbacks: {
            title: function(context) {
              // YouTube Studio style: just the date
              return context[0].label
            },
            label: function(context) {
              // YouTube Studio style: just the number, nicely formatted
              return context.parsed.y.toLocaleString()
            }
          }
        }
      },
      scales: {
        x: {
          display: true,
          type: 'category',
          position: 'bottom',
          grid: {
            display: true,
            drawOnChartArea: true,
            drawTicks: true,
            color: colors.grid,
            lineWidth: 1
          },
          ticks: {
            display: true,
            color: colors.text,
            font: {
              size: 12,
              weight: 'normal',
              family: "'Inter', -apple-system, BlinkMacSystemFont, sans-serif"
            },
            maxRotation: 45,
            minRotation: 0,
            maxTicksLimit: 10,
            padding: 8,
            autoSkip: true,
            autoSkipPadding: 10
          },
          title: {
            display: false
          },
          border: {
            display: true,
            color: colors.text,
            width: 1
          }
        },
        y: {
          display: true,
          type: 'linear',
          position: 'left',
          beginAtZero: true,
          grace: '5%',
          grid: {
            display: true,
            drawOnChartArea: true,
            drawTicks: true,
            color: colors.grid,
            lineWidth: 1
          },
          ticks: {
            display: true,
            color: colors.text,
            font: {
              size: 12,
              weight: 'normal',
              family: "'Inter', -apple-system, BlinkMacSystemFont, sans-serif"
            },
            padding: 8,
            stepSize: null,
            callback: function(value) {
              if (value >= 1000000) {
                return (value / 1000000).toFixed(1) + 'M'
              } else if (value >= 1000) {
                return (value / 1000).toFixed(1) + 'K'
              }
              return value.toLocaleString()
            }
          },
          title: {
            display: false
          },
          border: {
            display: true,
            color: colors.text,
            width: 1
          }
        }
      },
      animation: {
        duration: 750,
        easing: 'easeInOutQuart'
      }
    }
  }

  // Start background job monitoring
  startBackgroundMonitoring() {
    console.log('🎬 [ViewsChart] Starting background job monitoring...')
    
    // Clear existing interval
    if (this.backgroundPollInterval) {
      clearInterval(this.backgroundPollInterval)
    }
    
    // Track when jobs were last detected as complete
    let lastJobsCompleteCheck = 0
    
    // Start monitoring every 15 seconds
    this.backgroundPollInterval = setInterval(async () => {
      try {
        const response = await fetch('/api/realtime/job_status', {
          method: 'GET',
          credentials: 'same-origin',
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'X-Requested-With': 'XMLHttpRequest'
          }
        })
        
        if (response.ok) {
          const status = await response.json()
          const now = Date.now()
          
          // Only refresh chart if jobs just completed (not if they've been complete for a while)
          if (status.critical_jobs_complete && status.has_data) {
            if (now - lastJobsCompleteCheck > 45000) { // Only refresh if >45 seconds since last check
              console.log('🔄 [ViewsChart] Fresh job completion detected - checking for new data')
              await this.loadChartData() // Will only re-render if data actually changed
              lastJobsCompleteCheck = now
            }
            // Remove the "skipping redundant refresh" log - too noisy
          } else if (!status.critical_jobs_complete) {
            // Reset the timer when jobs are running
            lastJobsCompleteCheck = 0
          }
          
          // Stop monitoring if no jobs are running AND we have data
          if (!status.has_active_jobs && status.has_data) {
            console.log('✅ [ViewsChart] No active jobs and data loaded - stopping monitoring')
            clearInterval(this.backgroundPollInterval)
            this.backgroundPollInterval = null
          }
        }
      } catch (error) {
        console.warn('⚠️ [ViewsChart] Background monitoring error:', error)
      }
    }, 15000) // 15 second intervals
  }

  // Show loading animation
  showLoading() {
    if (this.hasLoadingTarget) {
      this.loadingTarget.classList.remove('d-none')
      console.log('⏳ [ViewsChart] Loading animation shown')
    }
  }

  // Show circle loading spinner
  showCircleLoader() {
    if (!this.hasCanvasTarget) return
    
    const container = this.canvasTarget.parentElement
    if (!container) return
    
    // Remove any existing loader
    this.hideCircleLoader()
    
    // Create circle loader overlay
    const loaderOverlay = document.createElement('div')
    loaderOverlay.id = 'chart-circle-loader'
    loaderOverlay.innerHTML = `
      <div class="circle-loader-container">
        <div class="circle-loader">
          <div class="circle-loader-inner">
            <div class="circle-loader-arc"></div>
          </div>
        </div>
        <p class="circle-loader-text">Loading chart data...</p>
      </div>
    `
    
    // Add styles
    loaderOverlay.style.cssText = `
      position: absolute;
      top: 0;
      left: 0;
      right: 0;
      bottom: 0;
      background: rgba(255, 255, 255, 0.95);
      backdrop-filter: blur(2px);
      display: flex;
      align-items: center;
      justify-content: center;
      z-index: 1000;
      border-radius: 8px;
    `
    
    // Ensure container is positioned relative
    if (window.getComputedStyle(container).position === 'static') {
      container.style.position = 'relative'
    }
    
    // Add CSS for circle loader animation
    if (!document.getElementById('chart-loader-styles')) {
      const styles = document.createElement('style')
      styles.id = 'chart-loader-styles'
      styles.textContent = `
        .circle-loader-container {
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 20px;
        }
        
        .circle-loader {
          width: 50px;
          height: 50px;
          position: relative;
        }
        
        .circle-loader-inner {
          width: 100%;
          height: 100%;
          position: relative;
        }
        
        .circle-loader-arc {
          width: 100%;
          height: 100%;
          border: 3px solid #e5e7eb;
          border-top: 3px solid #3b82f6;
          border-radius: 50%;
          animation: circle-spin 1s linear infinite;
        }
        
        @keyframes circle-spin {
          0% { transform: rotate(0deg); }
          100% { transform: rotate(360deg); }
        }
        
        .circle-loader-text {
          margin: 0;
          color: #6b7280;
          font-size: 14px;
          font-weight: 500;
          text-align: center;
        }
        
        /* Dark mode styles */
        [data-theme="dark"] .circle-loader-text {
          color: #9ca3af;
        }
        
        [data-theme="dark"] .circle-loader-arc {
          border-color: #374151;
          border-top-color: #60a5fa;
        }
        
        [data-theme="dark"] #chart-circle-loader {
          background: rgba(17, 24, 39, 0.95) !important;
        }
      `
      document.head.appendChild(styles)
    }
    
    container.appendChild(loaderOverlay)
    console.log('⭕ [ViewsChart] Circle loader shown')
  }

  // Hide circle loading spinner
  hideCircleLoader() {
    const loader = document.getElementById('chart-circle-loader')
    if (loader) {
      loader.remove()
      console.log('✅ [ViewsChart] Circle loader hidden')
    }
  }

  // Hide loading animation
  hideLoading() {
    if (this.hasLoadingTarget) {
      // Small delay to ensure animation is visible
      setTimeout(() => {
        this.loadingTarget.classList.add('d-none')
        console.log('✅ [ViewsChart] Loading animation hidden')
        
        // Check if chart is still visible after hiding loading
        setTimeout(() => {
          if (this.chartInstance && this.hasCanvasTarget) {
            const rect = this.canvasTarget.getBoundingClientRect()
            const style = window.getComputedStyle(this.canvasTarget)
            if (rect.width === 0 || rect.height === 0 || style.display === 'none') {
              console.warn('⚠️ [POST-LOADING-HIDE] Chart canvas hidden after loading animation hidden', {
                dimensions: `${rect.width}x${rect.height}`,
                display: style.display,
                visibility: style.visibility
              })
            }
          }
        }, 100)
      }, 300)
    }
  }

  // Show error message
  showError(message) {
    this.hideLoading()
    
    if (this.hasCanvasTarget) {
      this.canvasTarget.innerHTML = `
        <div class="d-flex flex-column align-items-center justify-content-center h-100 text-muted">
          <div class="mb-3">
            <svg width="48" height="48" fill="currentColor" viewBox="0 0 24 24">
              <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-2 15l-5-5 1.41-1.41L10 14.17l7.59-7.59L19 8l-9 9z"/>
            </svg>
          </div>
          <p class="mb-2 fw-medium">Chart Error</p>
          <p class="small text-center">${message}</p>
          <button class="btn btn-sm btn-outline-primary mt-2" onclick="location.reload()">
            Refresh Page
          </button>
        </div>
      `
    }
    
    console.error('❌ [ViewsChart] Error displayed:', message)
  }

  // Simple visibility monitoring - only alerts when chart actually gets hidden
  startVisibilityMonitor() {
    if (!this.hasCanvasTarget) return
    
    let lastVisible = true
    
    this.visibilityWatcher = setInterval(() => {
      const canvasRect = this.canvasTarget.getBoundingClientRect()
      const canvasStyle = window.getComputedStyle(this.canvasTarget)
      const containerStyle = window.getComputedStyle(this.element)
      
      const isVisible = canvasStyle.display !== 'none' && 
                       canvasStyle.visibility !== 'hidden' && 
                       containerStyle.display !== 'none' &&
                       canvasRect.width > 0 && 
                       canvasRect.height > 0
      
      // Only log when visibility changes
      if (isVisible !== lastVisible) {
        const loadingVisible = this.hasLoadingTarget ? 
          !this.loadingTarget.classList.contains('d-none') : false
          
        if (!isVisible) {
          console.warn('🚨 [CHART-HIDDEN]', {
            timestamp: new Date().toISOString(),
            canvasDisplay: canvasStyle.display,
            canvasVisibility: canvasStyle.visibility,
            containerDisplay: containerStyle.display,
            canvasDimensions: `${canvasRect.width}x${canvasRect.height}`,
            loadingStillVisible: loadingVisible,
            chartInstanceExists: !!this.chartInstance,
            hasData: !!this.lastRenderedData
          })
        } else {
          console.log('✅ [CHART-VISIBLE]', {
            timestamp: new Date().toISOString(),
            loadingHidden: !loadingVisible,
            chartReady: !!this.chartInstance
          })
        }
        lastVisible = isVisible
      }
    }, 2000) // Check every 2 seconds
  }

  stopVisibilityMonitor() {
    if (this.visibilityWatcher) {
      clearInterval(this.visibilityWatcher)
      this.visibilityWatcher = null
    }
  }

  // Manual debug method - call from console: document.querySelector('[data-controller="views-chart"]').viewsChartController.debugNow()
  debugNow() {
    console.group('🐛 [DEEP-DEBUG] ViewsChart Visual Analysis')
    
    // Basic status
    console.log('📊 Chart Instance:', !!this.chartInstance)
    console.log('📦 Has Data:', !!this.lastRenderedData, `(${this.lastRenderedData?.metrics?.length || 0} metrics)`)
    console.log('🎯 Canvas Target:', this.hasCanvasTarget)
    console.log('⏳ Loading Target:', this.hasLoadingTarget)
    
    if (this.hasCanvasTarget) {
      const canvas = this.canvasTarget
      const rect = canvas.getBoundingClientRect()
      const style = window.getComputedStyle(canvas)
      
      // Canvas element analysis
      console.log('📐 Canvas Element Dimensions:', `${rect.width}x${rect.height}`)
      console.log('🎨 Canvas Display:', style.display)
      console.log('👁️ Canvas Visibility:', style.visibility)
      console.log('🫥 Canvas Opacity:', style.opacity)
      console.log('📍 Canvas Position:', style.position)
      console.log('🎯 Canvas Z-Index:', style.zIndex)
      
      // Canvas HTML attributes
      console.log('📏 Canvas HTML Size:', `${canvas.width}x${canvas.height}`)
      console.log('🏷️ Canvas ID:', canvas.id)
      console.log('📝 Canvas Classes:', canvas.className)
      
      // Chart.js specific debugging
      if (this.chartInstance) {
        const chartCanvas = this.chartInstance.canvas
        const chartCtx = this.chartInstance.ctx
        console.log('🎨 Chart Canvas Same Element:', canvas === chartCanvas)
        console.log('🖼️ Chart Canvas Size:', `${chartCanvas.width}x${chartCanvas.height}`)
        console.log('🎭 Chart Context Valid:', !!chartCtx)
        
        // Check if anything is actually drawn
        try {
          const imageData = chartCtx.getImageData(0, 0, chartCanvas.width, chartCanvas.height)
          const pixels = imageData.data
          let hasNonWhitePixels = false
          for (let i = 0; i < pixels.length; i += 4) {
            // Check if pixel is not white (255,255,255)
            if (pixels[i] !== 255 || pixels[i+1] !== 255 || pixels[i+2] !== 255) {
              hasNonWhitePixels = true
              break
            }
          }
          console.log('🎨 Canvas Has Content:', hasNonWhitePixels)
        } catch (e) {
          console.log('🎨 Canvas Content Check Failed:', e.message)
        }
        
        // Chart.js internal state
        console.log('📊 Chart Data Points:', this.chartInstance.data?.datasets?.[0]?.data?.length || 0)
        console.log('📈 Chart Scales:', Object.keys(this.chartInstance.scales || {}))
        console.log('🎯 Chart Options:', !!this.chartInstance.options)
      }
    }
    
    // Container analysis
    const containerRect = this.element.getBoundingClientRect()
    const containerStyle = window.getComputedStyle(this.element)
    console.log('📦 Container Dimensions:', `${containerRect.width}x${containerRect.height}`)
    console.log('🎨 Container Display:', containerStyle.display)
    console.log('📦 Container Overflow:', containerStyle.overflow)
    console.log('📍 Container Position:', containerStyle.position)
    console.log('🎯 Container Z-Index:', containerStyle.zIndex)
    
    // Loading state
    if (this.hasLoadingTarget) {
      const loadingRect = this.loadingTarget.getBoundingClientRect()
      const loadingStyle = window.getComputedStyle(this.loadingTarget)
      console.log('⏳ Loading Hidden Class:', this.loadingTarget.classList.contains('d-none'))
      console.log('⏳ Loading Dimensions:', `${loadingRect.width}x${loadingRect.height}`)
      console.log('⏳ Loading Display:', loadingStyle.display)
      console.log('⏳ Loading Z-Index:', loadingStyle.zIndex)
    }
    
    // Parent hierarchy check
    let parent = this.element.parentElement
    let level = 1
    while (parent && level <= 3) {
      const parentStyle = window.getComputedStyle(parent)
      console.log(`👨‍👩‍👧‍👦 Parent ${level}:`, {
        tag: parent.tagName,
        display: parentStyle.display,
        overflow: parentStyle.overflow,
        position: parentStyle.position,
        zIndex: parentStyle.zIndex
      })
      parent = parent.parentElement
      level++
    }
    
    console.groupEnd()
  }

  // Event handlers
  handleUpdateEvent(event) {
    console.log('🔄 [ViewsChart] Update event received')
    this.loadChartData() // Will only re-render if data changed
  }

  handleThemeChange(event) {
    console.log('🎨 [ViewsChart] Theme change detected - forcing chart update')
    
    // Get new theme and colors
    const newTheme = this.getCurrentTheme()
    const newColors = this.getThemeColors(newTheme)
    console.log('🎨 [ViewsChart] New theme colors:', newColors)
    
    // Re-render chart with new theme colors
    if (this.lastRenderedData) {
      console.log('🔄 [ViewsChart] Re-rendering chart with new theme...')
      this.renderChart(this.lastRenderedData)
    } else {
      console.warn('⚠️ [ViewsChart] No cached data for theme update - refetching...')
      this.loadChartData()
    }
  }
} 
