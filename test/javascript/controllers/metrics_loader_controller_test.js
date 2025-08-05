// test/javascript/controllers/metrics_loader_controller_test.js
import { Application } from "@hotwired/stimulus"
import MetricsLoaderController from "../../../app/javascript/controllers/metrics_loader_controller"

// Mock fetch globally
global.fetch = jest.fn()

describe("MetricsLoaderController", () => {
  let application
  let controller
  let element

  beforeEach(() => {
    // Set up DOM
    document.body.innerHTML = `
      <div data-controller="metrics-loader" 
           data-metrics-loader-loading-value="true"
           data-metrics-loader-refresh-interval-value="1000">
        <div data-metrics-loader-target="loadingState">Loading...</div>
        <div data-metrics-loader-target="metricsCards">Metrics</div>
      </div>
    `
    
    element = document.querySelector('[data-controller="metrics-loader"]')
    
    // Set up Stimulus application
    application = Application.start()
    application.register("metrics-loader", MetricsLoaderController)
    
    controller = application.controllers.find(c => c.element === element)
  })

  afterEach(() => {
    application.stop()
    jest.clearAllMocks()
    jest.clearAllTimers()
  })

  describe("initialization", () => {
    test("should connect and log connection", () => {
      const consoleSpy = jest.spyOn(console, 'log').mockImplementation()
      
      // Trigger connect by changing the controller
      element.setAttribute('data-controller', 'metrics-loader')
      
      expect(consoleSpy).toHaveBeenCalledWith("📊 Metrics Loader connected")
      consoleSpy.mockRestore()
    })

    test("should start polling when loading is true", () => {
      jest.useFakeTimers()
      
      // Should start polling on connect
      expect(controller.pollingInterval).toBeDefined()
      
      jest.useRealTimers()
    })

    test("should set default refresh interval", () => {
      expect(controller.refreshIntervalValue).toBe(1000) // Set in test data
    })
  })

  describe("polling behavior", () => {
    beforeEach(() => {
      jest.useFakeTimers()
    })

    afterEach(() => {
      jest.useRealTimers()
    })

    test("should poll for updates at specified interval", () => {
      const checkForUpdatesSpy = jest.spyOn(controller, 'checkForUpdates').mockImplementation()
      
      controller.startPolling()
      
      // Should not call immediately
      expect(checkForUpdatesSpy).not.toHaveBeenCalled()
      
      // Should call after interval
      jest.advanceTimersByTime(1000)
      expect(checkForUpdatesSpy).toHaveBeenCalledTimes(1)
      
      // Should call again after another interval
      jest.advanceTimersByTime(1000)
      expect(checkForUpdatesSpy).toHaveBeenCalledTimes(2)
    })

    test("should stop polling when requested", () => {
      controller.startPolling()
      expect(controller.pollingInterval).not.toBeNull()
      
      controller.stopPolling()
      expect(controller.pollingInterval).toBeNull()
    })
  })

  describe("checking for updates", () => {
    test("should make API request with current URL parameters", async () => {
      const mockResponse = {
        ok: true,
        json: async () => ({
          success: true,
          kpis: {
            views: { value: 1000 },
            subscribers: { value: 10 },
            revenue: { value: 5.0 }
          }
        })
      }
      
      fetch.mockResolvedValueOnce(mockResponse)
      
      // Mock window.location.search
      Object.defineProperty(window, 'location', {
        value: { search: '?period=last_28&channel=123' },
        writable: true
      })
      
      await controller.checkForUpdates()
      
      expect(fetch).toHaveBeenCalledWith(
        '/api/v1/analytics/kpi_summary?period=last_28&channel=123',
        expect.objectContaining({
          method: 'GET',
          headers: expect.objectContaining({
            'Accept': 'application/json',
            'X-Requested-With': 'XMLHttpRequest'
          })
        })
      )
    })

    test("should refresh page when data becomes available", async () => {
      const mockResponse = {
        ok: true,
        json: async () => ({
          success: true,
          kpis: {
            views: { value: 1000 }
          }
        })
      }
      
      fetch.mockResolvedValueOnce(mockResponse)
      
      // Mock window.location.reload
      const reloadSpy = jest.fn()
      Object.defineProperty(window, 'location', {
        value: { reload: reloadSpy, search: '' },
        writable: true
      })
      
      await controller.checkForUpdates()
      
      expect(reloadSpy).toHaveBeenCalled()
    })

    test("should continue polling when no data available", async () => {
      const mockResponse = {
        ok: true,
        json: async () => ({
          success: true,
          kpis: {
            views: { value: 0 },
            subscribers: { value: 0 },
            revenue: { value: 0 }
          }
        })
      }
      
      fetch.mockResolvedValueOnce(mockResponse)
      
      const consoleSpy = jest.spyOn(console, 'log').mockImplementation()
      
      await controller.checkForUpdates()
      
      expect(consoleSpy).toHaveBeenCalledWith("⏳ Data still loading...")
      consoleSpy.mockRestore()
    })

    test("should handle API errors gracefully", async () => {
      fetch.mockRejectedValueOnce(new Error('Network error'))
      
      const consoleErrorSpy = jest.spyOn(console, 'error').mockImplementation()
      
      await controller.checkForUpdates()
      
      expect(consoleErrorSpy).toHaveBeenCalledWith(
        "❌ Failed to check for metric updates:",
        expect.any(Error)
      )
      consoleErrorSpy.mockRestore()
    })
  })

  describe("data detection", () => {
    test("should detect when meaningful data is available", () => {
      const kpis = {
        views: { value: 1000 },
        subscribers: { value: 0 },
        revenue: { value: 0 }
      }
      
      expect(controller.hasDataBeenLoaded(kpis)).toBe(true)
    })

    test("should detect when no meaningful data is available", () => {
      const kpis = {
        views: { value: 0 },
        subscribers: { value: 0 },
        revenue: { value: 0 }
      }
      
      expect(controller.hasDataBeenLoaded(kpis)).toBe(false)
    })

    test("should handle missing kpis data", () => {
      expect(controller.hasDataBeenLoaded(null)).toBe(false)
      expect(controller.hasDataBeenLoaded(undefined)).toBe(false)
    })
  })

  describe("error handling", () => {
    beforeEach(() => {
      jest.useFakeTimers()
    })

    afterEach(() => {
      jest.useRealTimers()
    })

    test("should show error state after prolonged failures", async () => {
      fetch.mockRejectedValue(new Error('Persistent error'))
      
      // Set error start time to 6 minutes ago
      controller.errorStartTime = Date.now() - 360000
      
      await controller.checkForUpdates()
      
      expect(controller.pollingInterval).toBeNull()
      
      const loadingStateElement = element.querySelector('[data-metrics-loader-target="loadingState"]')
      expect(loadingStateElement.innerHTML).toContain('Failed to load data')
    })
  })
})