// Import and register all your controllers from the controllers directory
import { application } from "controllers/application"
import viewsChartController from "controllers/views_chart_controller";
import exportReportController from "controllers/export_report_controller";
import kpiSummaryController from "controllers/kpi_summary_controller";
import chatSystemController from "controllers/chat_system_controller";
import TimePeriodController from "controllers/time_period_controller";
import subscriberCountdownController from "controllers/subscriber_countdown_controller";
import dashboardToolbarController from "controllers/dashboard_toolbar_controller";
application.register("views-chart", viewsChartController);
application.register("export-report", exportReportController);
application.register("kpi-summary", kpiSummaryController);
application.register("chat-system", chatSystemController);
application.register("time-period", TimePeriodController);
application.register("subscriber-countdown", subscriberCountdownController);
application.register("dashboard-toolbar", dashboardToolbarController);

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
