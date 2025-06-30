import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"

// Connects to data-controller="tiktok-analytics"
export default class extends Controller {
  static targets = ["liveFollowers", "liveViews", "liveLikes", "chart", "status", "lastUpdate"]
  static values = { 
    subscriptionId: Number,
    updateInterval: { type: Number, default: 30000 }, // 30 seconds
    animationSpeed: { type: Number, default: 2000 } // 2 seconds for counter animations
  }

  connect() {
    console.log("TikTok Analytics controller connected")
    
    this.isConnected = true
    this.currentStats = {}
    this.targetStats = {}
    this.animationFrames = {}
    
    // Initialize chart if target exists
    if (this.hasChartTarget) {
      this.initializeChart()
    }
    
    // Start live updates
    this.startLiveUpdates()
    
    // Connect to ActionCable for real-time updates
    this.connectToCable()
  }

  disconnect() {
    console.log("TikTok Analytics controller disconnected")
    this.isConnected = false
    
    // Clear intervals
    if (this.updateInterval) {
      clearInterval(this.updateInterval)
    }
    
    // Stop animation frames
    Object.values(this.animationFrames).forEach(frame => {
      if (frame) cancelAnimationFrame(frame)
    })
    
    // Disconnect from ActionCable
    if (this.cable) {
      this.cable.disconnect()
    }
    
    // Destroy chart
    if (this.chart) {
      this.chart.destroy()
    }
  }

  initializeChart() {
    const ctx = this.chartTarget.getContext('2d')
    
    this.chart = new Chart(ctx, {
      type: 'line',
      data: {
        labels: [],
        datasets: [
          {
            label: 'Views',
            data: [],
            borderColor: '#ff0050',
            backgroundColor: 'rgba(255, 0, 80, 0.1)',
            fill: true,
            tension: 0.4,
            pointRadius: 2,
            pointHoverRadius: 4
          },
          {
            label: 'Likes',
            data: [],
            borderColor: '#25f4ee',
            backgroundColor: 'rgba(37, 244, 238, 0.1)',
            fill: false,
            tension: 0.4,
            pointRadius: 2,
            pointHoverRadius: 4
          }
        ]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        interaction: {
          intersect: false,
          mode: 'index'
        },
        plugins: {
          legend: {
            position: 'top',
            labels: {
              usePointStyle: true,
              padding: 20,
              color: '#666'
            }
          },
          tooltip: {
            backgroundColor: 'rgba(0, 0, 0, 0.8)',
            titleColor: '#fff',
            bodyColor: '#fff',
            borderColor: '#ff0050',
            borderWidth: 1,
            cornerRadius: 8,
            displayColors: true,
            callbacks: {
              title: function(context) {
                return `Time: ${context[0].label}`
              },
              label: function(context) {
                const value = context.parsed.y.toLocaleString()
                return `${context.dataset.label}: ${value}`
              }
            }
          }
        },
        scales: {
          x: {
            display: true,
            title: {
              display: true,
              text: 'Time (48 Hours)',
              color: '#666'
            },
            grid: {
              color: 'rgba(0, 0, 0, 0.1)'
            },
            ticks: {
              color: '#666',
              maxTicksLimit: 12
            }
          },
          y: {
            display: true,
            title: {
              display: true,
              text: 'Count',
              color: '#666'
            },
            grid: {
              color: 'rgba(0, 0, 0, 0.1)'
            },
            ticks: {
              color: '#666',
              callback: function(value) {
                return value.toLocaleString()
              }
            }
          }
        },
        animation: {
          duration: 1000,
          easing: 'easeInOutQuart'
        }
      }
    })
    
    // Load initial chart data
    this.updateChartData()
  }

  startLiveUpdates() {
    // Initial load
    this.updateLiveStats()
    
    // Set up periodic updates
    this.updateInterval = setInterval(() => {
      if (this.isConnected) {
        this.updateLiveStats()
      }
    }, this.updateIntervalValue)
  }

  async updateLiveStats() {
    try {
      this.setStatus('Updating...', 'text-warning')
      
      const response = await fetch('/analytics/tiktok_live_stats', {
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })
      
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`)
      }
      
      const data = await response.json()
      
      if (data.success) {
        this.updateCounters(data.data.current)
        this.setStatus('Live', 'text-success')
        this.updateLastUpdateTime()
      } else {
        throw new Error(data.error || 'Failed to fetch stats')
      }
    } catch (error) {
      console.error('Error updating live stats:', error)
      this.setStatus('Error', 'text-danger')
    }
  }

  async updateChartData() {
    if (!this.hasChartTarget || !this.chart) return
    
    try {
      const response = await fetch('/analytics/tiktok_chart_data?hours=48', {
        headers: {
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest'
        }
      })
      
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`)
      }
      
      const data = await response.json()
      
      if (data.success) {
        this.chart.data.labels = data.data.labels
        this.chart.data.datasets = data.data.datasets
        this.chart.update('active')
      }
    } catch (error) {
      console.error('Error updating chart data:', error)
    }
  }

  updateCounters(newStats) {
    // Store target values for smooth animation
    this.targetStats = newStats
    
    // Animate each counter
    if (this.hasLiveFollowersTarget) {
      this.animateCounter('followers', this.liveFollowersTarget, newStats.followers)
    }
    
    if (this.hasLiveViewsTarget) {
      this.animateCounter('views', this.liveViewsTarget, newStats.views)
    }
    
    if (this.hasLiveLikesTarget) {
      this.animateCounter('likes', this.liveLikesTarget, newStats.likes)
    }
  }

  animateCounter(key, element, targetValue) {
    const currentValue = parseInt(element.textContent.replace(/,/g, '')) || 0
    const difference = targetValue - currentValue
    const duration = this.animationSpeedValue
    const steps = 60 // 60 FPS
    const stepValue = difference / steps
    const stepDuration = duration / steps
    
    let currentStep = 0
    
    // Cancel any existing animation for this counter
    if (this.animationFrames[key]) {
      cancelAnimationFrame(this.animationFrames[key])
    }
    
    const animate = () => {
      currentStep++
      const newValue = Math.round(currentValue + (stepValue * currentStep))
      
      // Add pulsing effect during animation
      element.classList.add('counter-pulse')
      element.textContent = newValue.toLocaleString()
      
      if (currentStep < steps && this.isConnected) {
        this.animationFrames[key] = setTimeout(() => requestAnimationFrame(animate), stepDuration)
      } else {
        // Animation complete
        element.textContent = targetValue.toLocaleString()
        element.classList.remove('counter-pulse')
        delete this.animationFrames[key]
      }
    }
    
    if (difference !== 0) {
      animate()
    }
  }

  connectToCable() {
    if (!this.subscriptionIdValue) return
    
    this.cable = createConsumer()
    this.subscription = this.cable.subscriptions.create(
      {
        channel: "TikTokAnalyticsChannel",
        subscription_id: this.subscriptionIdValue
      },
      {
        connected: () => {
          console.log("Connected to TikTok analytics channel")
        },
        
        disconnected: () => {
          console.log("Disconnected from TikTok analytics channel")
        },
        
        received: (data) => {
          console.log("Received TikTok analytics update:", data)
          
          if (data.type === 'live_stats' && data.stats) {
            this.updateCounters(data.stats)
          }
          
          if (data.type === 'chart_update' && this.chart) {
            this.updateChartData()
          }
        }
      }
    )
  }

  setStatus(text, className) {
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = text
      this.statusTarget.className = `badge ${className}`
    }
  }

  updateLastUpdateTime() {
    if (this.hasLastUpdateTarget) {
      const now = new Date()
      this.lastUpdateTarget.textContent = now.toLocaleTimeString()
    }
  }

  // Manual refresh action
  refresh() {
    console.log("Manual refresh triggered")
    this.updateLiveStats()
    
    if (this.hasChartTarget) {
      this.updateChartData()
    }
  }

  // Toggle real-time updates
  toggleUpdates() {
    if (this.updateInterval) {
      clearInterval(this.updateInterval)
      this.updateInterval = null
      this.setStatus('Paused', 'text-secondary')
    } else {
      this.startLiveUpdates()
      this.setStatus('Live', 'text-success')
    }
  }
} 