import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="dashboard-toolbar"
export default class extends Controller {
  static targets = ["refreshButton", "refreshSpinner", "refreshIcon"]

  connect() {
    console.log("🛠️ Dashboard Toolbar connected")
    window.__paintProbeLog && window.__paintProbeLog.push({ at: `${performance.now().toFixed(1)}ms`, event: "stimulus-connect", ctrl: "dashboard_toolbar", theme: document.documentElement.getAttribute("data-theme") });
  }

  // Share dashboard link
  async shareLink() {
    try {
      console.log("🔗 Creating shareable dashboard link...")
      this.showNotification("Creating share link...", "info")
      
      // Get current dashboard filters
      const urlParams = new URLSearchParams(window.location.search)
      const period = urlParams.get('period') || 'last_28'
      const platform = urlParams.get('platform') || null
      
      // Create share link via API
      const response = await fetch('/api/v1/share_links', {
        method: 'POST',
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'X-Requested-With': 'XMLHttpRequest',
          'X-CSRF-Token': this.getCSRFToken()
        },
        body: JSON.stringify({
          period: period,
          platform: platform,
          expires_in: '24h' // 24 hours default
        })
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const data = await response.json()
      
      if (data.success) {
        const shareUrl = data.share_link.url
        
        if (navigator.share) {
          // Use native sharing if available
          await navigator.share({
            title: 'CreatorHub Studio Dashboard',
            text: 'Check out my analytics dashboard!',
            url: shareUrl
          })
          console.log("✅ Shared successfully")
        } else {
          // Fallback: copy to clipboard
          await navigator.clipboard.writeText(shareUrl)
          this.showNotification(
            `Share link copied to clipboard! Link expires in ${data.share_link.expires_in_hours} hours.`, 
            "success"
          )
        }
      } else {
        throw new Error(data.error || "Failed to create share link")
      }
      
    } catch (error) {
      console.error("❌ Failed to create share link:", error)
      this.showNotification(`Failed to create share link: ${error.message}`, "error")
    }
  }

  // Download CSV export
  async downloadCsv() {
    try {
      console.log("📄 Downloading CSV export...")
      this.showNotification("Preparing CSV download...", "info")
      
      // Get current filters
      const urlParams = new URLSearchParams(window.location.search)
      const exportUrl = `/api/v1/analytics/export.csv?${urlParams.toString()}`
      
      // Create download link
      const link = document.createElement('a')
      link.href = exportUrl
      link.download = `dashboard-export-${new Date().toISOString().split('T')[0]}.csv`
      document.body.appendChild(link)
      link.click()
      document.body.removeChild(link)
      
      this.showNotification("CSV download started!", "success")
    } catch (error) {
      console.error("❌ CSV download failed:", error)
      this.showNotification("Failed to download CSV. Please try again.", "error")
    }
  }

  // Download PDF export
  async downloadPdf() {
    try {
      console.log("📑 Downloading PDF export...")
      this.showNotification("Generating PDF report...", "info")
      
      // Get current filters
      const urlParams = new URLSearchParams(window.location.search)
      const exportUrl = `/api/v1/analytics/export.pdf?${urlParams.toString()}`
      
      // Create download link
      const link = document.createElement('a')
      link.href = exportUrl
      link.download = `dashboard-report-${new Date().toISOString().split('T')[0]}.pdf`
      document.body.appendChild(link)
      link.click()
      document.body.removeChild(link)
      
      this.showNotification("PDF download started!", "success")
    } catch (error) {
      console.error("❌ PDF download failed:", error)
      this.showNotification("Failed to generate PDF. Please try again.", "error")
    }
  }

  // Refresh analytics data
  async refresh() {
    try {
      console.log("🔄 Refreshing analytics data...")
      
      this.showLoadingState()
      
      // Get current filters
      const urlParams = new URLSearchParams(window.location.search)
      const refreshUrl = `/api/v1/analytics/refresh?${urlParams.toString()}`
      
      const response = await fetch(refreshUrl, {
        method: 'POST',
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest',
          'X-CSRF-Token': this.getCSRFToken()
        }
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}: ${response.statusText}`)
      }

      const data = await response.json()
      
      if (data.success) {
        this.showNotification("Analytics data refreshed successfully!", "success")
        
        // Reload the page after a short delay to show updated data
        setTimeout(() => {
          window.location.reload()
        }, 1500)
      } else {
        throw new Error(data.message || "Refresh failed")
      }
      
    } catch (error) {
      console.error("❌ Refresh failed:", error)
      this.showNotification(`Failed to refresh data: ${error.message}`, "error")
    } finally {
      this.hideLoadingState()
    }
  }

  // Show loading state on refresh button
  showLoadingState() {
    if (this.hasRefreshButtonTarget) {
      this.refreshButtonTarget.disabled = true
    }
    
    if (this.hasRefreshSpinnerTarget) {
      this.refreshSpinnerTarget.classList.remove('d-none')
    }
    
    if (this.hasRefreshIconTarget) {
      this.refreshIconTarget.classList.add('d-none')
    }
  }

  // Hide loading state on refresh button
  hideLoadingState() {
    if (this.hasRefreshButtonTarget) {
      this.refreshButtonTarget.disabled = false
    }
    
    if (this.hasRefreshSpinnerTarget) {
      this.refreshSpinnerTarget.classList.add('d-none')
    }
    
    if (this.hasRefreshIconTarget) {
      this.refreshIconTarget.classList.remove('d-none')
    }
  }

  // Get CSRF token for POST requests
  getCSRFToken() {
    const token = document.querySelector('meta[name="csrf-token"]')
    return token ? token.getAttribute('content') : ''
  }

  // Show notification to user
  showNotification(message, type = 'info') {
    // Try to use the notification controller if available
    const notificationContainer = document.getElementById('notificationContainer')
    if (notificationContainer && notificationContainer.dataset.controller) {
      // Use the existing notification system
      const event = new CustomEvent('show-notification', {
        detail: { message, type }
      })
      notificationContainer.dispatchEvent(event)
    } else {
      // Fallback: simple alert
      alert(message)
    }
  }

  // Handle keyboard shortcuts
  keydown(event) {
    // Ctrl/Cmd + R for refresh
    if ((event.ctrlKey || event.metaKey) && event.key === 'r') {
      event.preventDefault()
      this.refresh()
    }
    
    // Ctrl/Cmd + S for CSV export
    if ((event.ctrlKey || event.metaKey) && event.key === 's') {
      event.preventDefault()
      this.downloadCsv()
    }
  }
}