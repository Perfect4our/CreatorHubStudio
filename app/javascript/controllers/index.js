// Import and register all your controllers from the controllers directory
import { application } from "controllers/application"
import viewsChartController from "controllers/views_chart_controller";
import exportReportController from "controllers/export_report_controller";
import kpiSummaryController from "controllers/kpi_summary_controller";
import chatSystemController from "controllers/chat_system_controller";
import TimePeriodController from "controllers/time_period_controller";
import subscriberCountdownController from "controllers/subscriber_countdown_controller";
import dashboardToolbarController from "controllers/dashboard_toolbar_controller";
import realtimeDashboardController from "controllers/realtime_dashboard_controller";
import realtimeVideosController from "controllers/realtime_videos_controller";
import realtimePlatformInsightsController from "controllers/realtime_platform_insights_controller";

// Glass homepage animation controllers
import revealController from "controllers/reveal_controller";
import countupController from "controllers/countup_controller";
import tiltController from "controllers/tilt_controller";
import magneticButtonController from "controllers/magnetic_button_controller";
import stickyNavController from "controllers/sticky_nav_controller";
import constellationController from "controllers/constellation_controller";
import themeController from "controllers/theme_controller";

application.register("views-chart", viewsChartController);
application.register("export-report", exportReportController);
application.register("kpi-summary", kpiSummaryController);
application.register("chat-system", chatSystemController);
application.register("time-period", TimePeriodController);
application.register("subscriber-countdown", subscriberCountdownController);
application.register("dashboard-toolbar", dashboardToolbarController);
application.register("realtime-dashboard", realtimeDashboardController);
application.register("realtime-videos", realtimeVideosController);
application.register("realtime-platform-insights", realtimePlatformInsightsController);

// Register glass homepage controllers
application.register("reveal", revealController);
application.register("countup", countupController);
application.register("tilt", tiltController);
application.register("magnetic-button", magneticButtonController);
application.register("sticky-nav", stickyNavController);
application.register("constellation", constellationController);
application.register("theme", themeController);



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
