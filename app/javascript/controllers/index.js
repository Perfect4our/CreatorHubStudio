// Import and register all your controllers from the controllers directory
import { application } from "controllers/application"
import viewsChartController from "controllers/views_chart_controller";
import exportReportController from "controllers/export_report_controller";
application.register("views-chart", viewsChartController);
application.register("export-report", exportReportController);

console.log("🚀 Stimulus application loaded")

// Make notification controller globally available for sidebar
window.notificationController = {
  showNotification: (message, type = 'info') => {
    // Find notification controller instance
    const notificationElement = document.querySelector('[data-controller*="notification"]')
    if (notificationElement) {
      const controller = application.getControllerForElementAndIdentifier(notificationElement, 'notification')
      if (controller) {
        controller.show(message, type)
      }
    } else {
      // Fallback to alert if no notification controller
      alert(message)
    }
  }
}
