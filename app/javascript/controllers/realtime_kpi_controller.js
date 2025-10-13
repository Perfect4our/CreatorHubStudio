// realtime_kpi_controller.js
// Purpose: Manages the 4 KPI cards on the dashboard (Views, Watch Time, Subscribers, Revenue)
// Displays server-rendered initial values, skeleton loaders, and provides methods for future updates

import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "views", "watchTime", "subscribers", "revenue",
    "viewsSkeleton", "viewsContent",
    "watchTimeSkeleton", "watchTimeContent",
    "subscribersSkeleton", "subscribersContent",
    "revenueSkeleton", "revenueContent"
  ]
  static values = {
    userId: Number,
    theme: String,
    showLoading: Boolean  // Server can tell us to show loading immediately
  }

  connect() {
    console.log("[RealtimeKPI] 🎯 CONNECTED - KPI cards initialized", {
      userId: this.userIdValue,
      theme: this.themeValue,
      showLoading: this.showLoadingValue,
      targets: {
        views: this.hasViewsTarget,
        watchTime: this.hasWatchTimeTarget,
        subscribers: this.hasSubscribersTarget,
        revenue: this.hasRevenueTarget
      },
      skeletonTargets: {
        viewsSkeleton: this.hasViewsSkeletonTarget,
        viewsContent: this.hasViewsContentTarget,
        watchTimeSkeleton: this.hasWatchTimeSkeletonTarget,
        watchTimeContent: this.hasWatchTimeContentTarget
      }
    })
    
    // DEBUG: Check initial visibility state
    if (this.hasViewsContentTarget) {
      console.log("[RealtimeKPI] 🔍 Initial state - viewsContent display:", window.getComputedStyle(this.viewsContentTarget).display)
      console.log("[RealtimeKPI] 🔍 Initial state - viewsSkeleton display:", window.getComputedStyle(this.viewsSkeletonTarget).display)
    }

    // Listen for KPI update events from other controllers
    this.element.addEventListener('kpi:update', this.handleKPIUpdate.bind(this))
    
    // Listen for loading events (e.g., from OAuth callbacks)
    this.element.addEventListener('kpi:loading', this.showLoading.bind(this))
    this.element.addEventListener('kpi:loaded', this.hideLoading.bind(this))
    
    // Always start with loading state visible (like views chart does)
    // This ensures skeleton loaders are shown initially until data arrives
    console.log("[RealtimeKPI] ⏳ Initializing with skeleton loaders visible")
    this.showLoading()
    
    // Check URL params for loading state (OAuth callbacks)
    this.checkLoadingState()
  }

  disconnect() {
    this.element.removeEventListener('kpi:update', this.handleKPIUpdate.bind(this))
    this.element.removeEventListener('kpi:loading', this.showLoading.bind(this))
    this.element.removeEventListener('kpi:loaded', this.hideLoading.bind(this))
  }
  
  // Check if we should show loading state based on URL parameters
  checkLoadingState() {
    const urlParams = new URLSearchParams(window.location.search)
    const statusParam = urlParams.get('status')
    const loadingParam = urlParams.get('loading')
    
    if (statusParam === 'loading_youtube' || loadingParam === 'youtube') {
      console.log("[RealtimeKPI] OAuth loading state detected - showing skeleton loaders")
      this.showLoading()
    }
  }
  
  // Show skeleton loaders for all KPI cards (matches views chart pattern)
  showLoading() {
    console.log("[RealtimeKPI] ⏳ Showing skeleton loaders - covering entire cards")
    
    // Show full-card overlay for each KPI using classList (like views chart)
    if (this.hasViewsSkeletonTarget) {
      this.viewsSkeletonTarget.classList.remove('d-none')
    }
    
    if (this.hasWatchTimeSkeletonTarget) {
      this.watchTimeSkeletonTarget.classList.remove('d-none')
    }
    
    if (this.hasSubscribersSkeletonTarget) {
      this.subscribersSkeletonTarget.classList.remove('d-none')
    }
    
    if (this.hasRevenueSkeletonTarget) {
      this.revenueSkeletonTarget.classList.remove('d-none')
    }
    
    // Auto-hide after 3 seconds if no data arrives (prevent stuck loading state)
    if (this.autoHideTimeout) {
      clearTimeout(this.autoHideTimeout)
    }
    this.autoHideTimeout = setTimeout(() => {
      console.log("[RealtimeKPI] ⏱️ Auto-hiding skeleton loaders after 3s timeout")
      this.hideLoading()
    }, 3000)
  }
  
  // Hide skeleton loaders and show real content (matches views chart pattern with 300ms delay)
  hideLoading() {
    // Clear auto-hide timeout if it exists
    if (this.autoHideTimeout) {
      clearTimeout(this.autoHideTimeout)
      this.autoHideTimeout = null
    }
    
    // Small delay to ensure animation is visible (like views chart)
    setTimeout(() => {
      console.log("[RealtimeKPI] ✅ Hiding skeleton loaders - revealing KPI values")
      
      // Hide full-card overlay for each KPI using classList (like views chart)
      if (this.hasViewsSkeletonTarget) {
        this.viewsSkeletonTarget.classList.add('d-none')
      }
      
      if (this.hasWatchTimeSkeletonTarget) {
        this.watchTimeSkeletonTarget.classList.add('d-none')
      }
      
      if (this.hasSubscribersSkeletonTarget) {
        this.subscribersSkeletonTarget.classList.add('d-none')
      }
      
      if (this.hasRevenueSkeletonTarget) {
        this.revenueSkeletonTarget.classList.add('d-none')
      }
      
      console.log("[RealtimeKPI] ✅ KPI values now visible with updated numbers")
    }, 300)
  }

  // Handle KPI update events from API calls or ActionCable
  handleKPIUpdate(event) {
    const { views, watch_hours, subs, revenue, changes } = event.detail
    
    console.log("[RealtimeKPI] Updating KPI values:", event.detail)
    
    // Hide loading state when we receive data
    this.hideLoading()

    if (views !== undefined) {
      this.updateCard(this.viewsTarget, views, changes?.views)
    }
    
    if (watch_hours !== undefined) {
      this.updateCard(this.watchTimeTarget, watch_hours, changes?.watch_hours, 'h')
    }
    
    if (subs !== undefined) {
      this.updateCard(this.subscribersTarget, subs, changes?.subs, '+')
    }
    
    if (revenue !== undefined) {
      this.updateCard(this.revenueTarget, revenue, changes?.revenue, '$', 2)
    }
  }

  // Update a single KPI card with new value and change percentage
  updateCard(target, value, changePercent = null, prefix = '', precision = 0) {
    if (!target) return

    // Update the main value
    const valueElement = target.querySelector('.kpi-value')
    if (valueElement) {
      const formattedValue = precision > 0 
        ? parseFloat(value).toFixed(precision)
        : this.formatNumber(value)
      
      valueElement.textContent = prefix ? `${prefix}${formattedValue}` : formattedValue
      this.animateElement(valueElement)
    }

    // Update the change indicator if provided
    if (changePercent !== null && changePercent !== undefined) {
      const changeElement = target.querySelector('.kpi-change')
      if (changeElement) {
        this.updateChangeIndicator(changeElement, changePercent)
      }
    }
  }

  // Update the change percentage indicator with proper styling
  updateChangeIndicator(element, changePercent) {
    const absChange = Math.abs(changePercent)
    
    if (changePercent > 0) {
      element.innerHTML = `<i class="fas fa-arrow-up me-1"></i>${absChange.toFixed(1)}%`
      element.className = 'small kpi-change text-success mt-1'
    } else if (changePercent < 0) {
      element.innerHTML = `<i class="fas fa-arrow-down me-1"></i>${absChange.toFixed(1)}%`
      element.className = 'small kpi-change text-danger mt-1'
    } else {
      element.innerHTML = `<i class="fas fa-minus me-1"></i>0%`
      element.className = 'small kpi-change text-muted mt-1'
    }
  }

  // Format numbers with thousand separators
  formatNumber(num) {
    return new Intl.NumberFormat('en-US').format(num)
  }

  // Add pulse animation to element
  animateElement(element) {
    element.classList.add('kpi-pulse')
    setTimeout(() => {
      element.classList.remove('kpi-pulse')
    }, 500)
  }

  // Method to manually refresh KPI data from API
  async refresh() {
    console.log("[RealtimeKPI] Refreshing KPI data from API...")
    
    try {
      const response = await fetch('/api/v1/analytics/kpi_summary', {
        credentials: 'same-origin',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`)
      }

      const data = await response.json()
      
      if (data.success && data.kpis) {
        // Dispatch event to update cards
        this.element.dispatchEvent(new CustomEvent('kpi:update', {
          detail: {
            views: data.kpis.views?.value,
            watch_hours: data.kpis.watch_time?.value,
            subs: data.kpis.subscribers?.value,
            revenue: data.kpis.revenue?.value,
            changes: {
              views: data.kpis.views?.change,
              watch_hours: data.kpis.watch_time?.change,
              subs: data.kpis.subscribers?.change,
              revenue: data.kpis.revenue?.change
            }
          },
          bubbles: true
        }))
      }
    } catch (error) {
      console.error("[RealtimeKPI] Failed to refresh KPI data:", error)
    }
  }
}

