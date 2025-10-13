// Import and register all your controllers from the controllers directory
import { application } from "controllers/application"

// CRITICAL: Import and register theme controller FIRST to prevent FOUC
import themeController from "controllers/theme_controller";
application.register("theme", themeController);

// Other dashboard controllers
import viewsChartController from "controllers/views_chart_controller";
import kpiSummaryController from "controllers/kpi_summary_controller";
import realtimeKpiController from "controllers/realtime_kpi_controller";
import chatSystemController from "controllers/chat_system_controller";
import TimePeriodController from "controllers/time_period_controller";
import subscriberCountdownController from "controllers/subscriber_countdown_controller";
import dashboardToolbarController from "controllers/dashboard_toolbar_controller";
import platformInsightsController from "controllers/platform_insights_controller";
import realtimeVideosController from "controllers/realtime_videos_controller";
import realtimeSubscribersController from "controllers/realtime_subscribers_controller";
// Removed controllers: subscriberEditor, exportReport, syncSession, mobile

// Glass homepage animation controllers
import revealController from "controllers/reveal_controller";
import countupController from "controllers/countup_controller";
import tiltController from "controllers/tilt_controller";
import magneticButtonController from "controllers/magnetic_button_controller";
import stickyNavController from "controllers/sticky_nav_controller";
import constellationController from "controllers/constellation_controller";

application.register("views-chart", viewsChartController);
application.register("kpi-summary", kpiSummaryController);
application.register("realtime-kpi", realtimeKpiController);
application.register("chat-system", chatSystemController);
application.register("time-period", TimePeriodController);
application.register("subscriber-countdown", subscriberCountdownController);
application.register("dashboard-toolbar", dashboardToolbarController);
application.register("platform-insights", platformInsightsController);
application.register("realtime-videos", realtimeVideosController);
application.register("realtime-subscribers", realtimeSubscribersController);

// Register glass homepage controllers
application.register("reveal", revealController);
application.register("countup", countupController);
application.register("tilt", tiltController);
application.register("magnetic-button", magneticButtonController);
application.register("sticky-nav", stickyNavController);
application.register("constellation", constellationController);



