import React, { useEffect, useRef, useState } from "react";

export default function ViewsChart({ dataEndpoint = "/api/v1/youtube_daily_metrics", refreshEndpoint = "/api/v1/youtube_daily_metrics/refresh", theme = "light" }) {
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [metrics, setMetrics] = useState([]);
  const [totalViews, setTotalViews] = useState(0);
  const [prevTotal, setPrevTotal] = useState(null);
  const [watchTime, setWatchTime] = useState(0);
  const [revenue, setRevenue] = useState(0);
  const [spikes, setSpikes] = useState([]);
  const [canViewSpikes, setCanViewSpikes] = useState(true);
  const [autoRefreshed, setAutoRefreshed] = useState(false);
  const [uploadMarkers, setUploadMarkers] = useState([]);
  const canvasRef = useRef(null);
  const chartRef = useRef(null);
  const [themeMode, setThemeMode] = useState(theme);
  const reportRef = useRef(null);

  // Observe theme changes (data-theme attr on <html>)
  useEffect(() => {
    const getThemeFromDom = () => {
      if (document.documentElement.dataset.theme) {
        return document.documentElement.dataset.theme === 'dark' ? 'dark' : 'light';
      }
      return document.documentElement.classList.contains('dark') ? 'dark' : 'light';
    };

    const observer = new MutationObserver(() => {
      const newTheme = getThemeFromDom();
      if (newTheme !== themeMode) setThemeMode(newTheme);
    });
    // Observe both data-theme attr and class attribute changes
    observer.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme', 'class'] });
    return () => observer.disconnect();
  }, [themeMode]);

  // Fetch metrics
  const fetchMetrics = () => {
    setLoading(true);
    fetch(dataEndpoint, {
      headers: { "Accept": "application/json" }
    })
      .then((res) => res.json())
      .then((json) => {
        if (json.success) {
          setMetrics(json.metrics || []);
          setTotalViews(json.total_views || 0);
          if (json.prev_total_views !== undefined) setPrevTotal(json.prev_total_views);
          if (json.total_watch_time !== undefined) setWatchTime(json.total_watch_time);
          if (json.total_revenue !== undefined) setRevenue(json.total_revenue);
          setSpikes(json.spikes || []);
          setCanViewSpikes(json.can_view_spikes !== false);
        }
      })
      .catch((e) => console.error("ViewsChart fetch error", e))
      .finally(() => setLoading(false));
  };

  useEffect(() => {
    fetchMetrics();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // After metrics set, auto-refresh if missing
  useEffect(() => {
    if (metrics.length && !autoRefreshed && metrics.some(m => m.status === 'missing')) {
      // Show banner
      window.notificationController?.showNotification('Some data is delayed. Fetching now…', 'info');
      handleRefresh();
      setAutoRefreshed(true);
    }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [metrics]);

  // Build / update chart when metrics ready or theme changes
  useEffect(() => {
    if (loading) return;
    const buildChart = async () => {
      // Load Chart.js if not global
      let ChartLib = window.Chart;
      if (!ChartLib) {
        const module = await import("chart.js/auto");
        ChartLib = module.default;
      }
      const colors = {
        text: themeMode === 'dark' ? '#e5e7eb' : '#374151',
        grid: themeMode === 'dark' ? '#374151' : '#e5e7eb',
        primaryBorder: themeMode === 'dark' ? '#4ade80' : '#2563eb',
        primaryFill: themeMode === 'dark' ? 'rgba(74,222,128,0.2)' : 'rgba(37,99,235,0.2)',
        spikeUp: themeMode === 'dark' ? 'rgba(34,197,94,0.9)' : 'rgba(34,197,94,0.9)',
        spikeDown: themeMode === 'dark' ? 'rgba(239,68,68,0.9)' : 'rgba(239,68,68,0.9)',
        upload: themeMode === 'dark' ? '#d1d5db' : '#6b7280',
        tooltipBg: themeMode === 'dark' ? '#111827' : '#f9fafb'
      };

      const ctx = canvasRef.current.getContext("2d");
      if (chartRef.current) {
        chartRef.current.destroy();
      }

      const labels = metrics.map((m) => {
        const date = new Date(m.date);
        return date.toLocaleDateString(undefined, { month: "short", day: "numeric" });
      });

      const viewsData = metrics.map((m) => (m.status === "success" || m.status === "estimated" ? m.views : null));

      const mainDataset = {
        label: "Views",
        data: viewsData,
        borderColor: colors.primaryBorder,
        backgroundColor: colors.primaryFill,
        fill: false,
        spanGaps: false,
        tension: 0.3,
      };

      const spikesDataset = canViewSpikes && spikes.length > 0 ? {
        type: "scatter",
        label: "Spikes",
        data: spikes.map(sp => {
          const idx = metrics.findIndex(m => m.date === sp.date);
          return { x: idx, y: metrics[idx] ? metrics[idx].views : 0, _custom: sp };
        }),
        pointBackgroundColor: spikes.map(sp => sp.type === 'up' ? colors.spikeUp : colors.spikeDown),
        pointRadius: 6,
        pointHoverRadius: 8,
      } : null;

      const uploadsDataset = uploadMarkers.length ? {
        type:'scatter',
        label:'Uploads',
        data: uploadMarkers.map(u=>{
          const idx = labels.indexOf(new Date(u.date).toLocaleDateString(undefined,{month:'short',day:'numeric'}));
          return {x:idx,y:0,_custom:u};
        }),
        pointBackgroundColor: colors.upload,
        pointRadius:4,
        pointHoverRadius:6,
      }:null;

      chartRef.current = new ChartLib(ctx, {
        type: "line",
        data: {
          labels,
          datasets: [
            mainDataset,
            ...(spikesDataset ? [spikesDataset] : []),
            ...(uploadsDataset ? [uploadsDataset] : [])
          ],
        },
        options: {
          responsive: true,
          plugins: {
            legend: { display: false },
            tooltip: {
              backgroundColor: colors.tooltipBg,
              borderColor: colors.grid,
              borderWidth: 1,
              titleColor: themeMode === 'dark' ? '#ffffff' : '#111827',
              bodyColor: themeMode === 'dark' ? '#ffffff' : '#111827',
              callbacks: {
                label: function (context) {
                  const m = metrics[context.dataIndex];
                  if (!m || m.status === "missing") {
                    return "Data not available yet";
                  }
                  return `${m.views.toLocaleString()} views`;
                },
                afterLabel: function(context) {
                  const m = metrics[context.dataIndex];
                  if (m && m.status === "estimated") {
                    return "(Estimated)";
                  }
                  if (context.dataset.label === 'Spikes' && context.raw?._custom?.insight) {
                    return 'AI: ' + context.raw._custom.insight;
                  }
                  if(context.dataset.label==='Uploads' && context.raw?._custom){
                    return context.raw._custom.title+" ("+new Date(context.raw._custom.date).toLocaleDateString()+")";
                  }
                },
              },
            },
          },
          scales: {
            y: {
              ticks: {
                color: colors.text,
                callback: function (value) {
                  if (value >= 1_000_000) return value / 1_000_000 + "M";
                  if (value >= 1_000) return value / 1_000 + "K";
                  return value;
                },
              },
              grid: {
                color: colors.grid,
              },
            },
            x: {
              ticks: { color: colors.text },
              grid: { display: false },
            },
          },
        },
      });
    };

    buildChart();
    // after data ready
    document.getElementById('save-report-btn')?.classList.remove('hidden');
    // cleanup on unmount
    return () => {
      if (chartRef.current) chartRef.current.destroy();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [loading, themeMode, metrics, spikes, canViewSpikes, uploadMarkers]);

  const handleRefresh = () => {
    setRefreshing(true);
    fetch(refreshEndpoint, {
      method: "POST",
      headers: {
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content,
      },
    })
      .then(() => {
        // Small delay to allow job to kick in
        setTimeout(fetchMetrics, 1500);
      })
      .finally(() => setRefreshing(false));
  };

  // Utils
  const formatDate = (dStr) => {
    if (!dStr) return '';
    const d = new Date(dStr);
    return d.toISOString().split('T')[0]; // YYYY-MM-DD
  };

  const generateCSVFromData = () => {
    if (!metrics?.length) return '';
    const header = ['Date','Views','Watch Time','Revenue'];
    const rows = metrics.map(m => [
      formatDate(m.date),
      m.views ?? '',
      m.watch_time ?? '',
      m.revenue ?? ''
    ]);
    return [header, ...rows].map(r => r.join(',')).join('\n');
  };

  const handleExportCSV = () => {
    const csv = generateCSVFromData();
    if (!csv) return;
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const start = formatDate(metrics[0]?.date);
    const end = formatDate(metrics[metrics.length-1]?.date);
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob);
    link.download = `youtube-views-${start}_to_${end}.csv`;
    link.click();
  };

  const handleExportPNG = () => {
    if (!chartRef.current) return;
    const originalCanvas = chartRef.current.canvas;
    // Create temp canvas with bg respecting theme
    const exportCanvas = document.createElement('canvas');
    exportCanvas.width = originalCanvas.width;
    exportCanvas.height = originalCanvas.height;
    const ctx = exportCanvas.getContext('2d');
    ctx.fillStyle = themeMode === 'dark' ? '#111827' : '#ffffff';
    ctx.fillRect(0,0,exportCanvas.width, exportCanvas.height);
    ctx.drawImage(originalCanvas, 0, 0);
    const pngUrl = exportCanvas.toDataURL('image/png');
    const start = formatDate(metrics[0]?.date);
    const end = formatDate(metrics[metrics.length-1]?.date);
    const link = document.createElement('a');
    link.href = pngUrl;
    link.download = `chart-${start}_to_${end}.png`;
    link.click();
  };

  const handleSaveAsReport = async () => {
    if (!reportRef.current) return;
    try {
      window.notificationController?.showNotification('Generating PDF…', 'info');
      const [{ default: html2canvas }, jsPDFModule] = await Promise.all([
        import('html2canvas'),
        import('jspdf')
      ]);
      const jsPDF = jsPDFModule.jsPDF || jsPDFModule.default;

      const canvas = await html2canvas(reportRef.current, {
        backgroundColor: themeMode === 'dark' ? '#111827' : '#ffffff',
        scale: 2
      });
      const imgData = canvas.toDataURL('image/png');
      const pdf = new jsPDF('p', 'mm', 'a4');
      const imgProps = pdf.getImageProperties(imgData);
      const pdfWidth = 210;
      const pdfHeight = (imgProps.height * pdfWidth) / imgProps.width;

      // Add branding logo
      try {
        const logoResp = await fetch('/icon.png');
        const logoBlob = await logoResp.blob();
        const reader = new FileReader();
        const logoDataUrl = await new Promise(res => {
          reader.onload = () => res(reader.result);
          reader.readAsDataURL(logoBlob);
        });
        pdf.addImage(logoDataUrl, 'PNG', 10, 10, 20, 20);
      } catch { /* ignore logo errors */ }

      pdf.addImage(imgData, 'PNG', 0, 30, pdfWidth, pdfHeight);

      pdf.setFontSize(10);
      pdf.setTextColor(150);
      pdf.text(`Generated by CreatorHub Studio • ${new Date().toLocaleDateString()}`, pdfWidth/2, pdf.internal.pageSize.getHeight() - 10, { align: 'center' });

      const start = new Date(metrics[0]?.date);
      const end = new Date(metrics[metrics.length-1]?.date);
      const fmt = (d)=>d.toLocaleDateString(undefined,{month:'short',day:'numeric'}).toLowerCase().replace(/\s/g,'');
      pdf.save(`creatorhub-report-${fmt(start)}-${fmt(end)}.pdf`);
      window.notificationController?.showNotification('PDF saved!', 'success');
    } catch (e) {
      console.error('PDF export failed', e);
      window.notificationController?.showNotification('Failed to generate PDF report', 'error');
    }
  };

  // Calculate trend message comparing current vs previous 28-day windows
  let trendMessage = "";
  if (prevTotal === null) {
    trendMessage = "We’re still collecting enough data to show trend changes. Check back soon!";
  } else {
    const curr = totalViews;
    const prev = prevTotal;
    if (prev === 0) {
      trendMessage = "We’re still collecting enough data to show trend changes. Check back soon!";
    } else {
      const changePct = Math.round(((curr - prev) / prev) * 100);
      if (Math.abs(changePct) > 10) {
        if (changePct > 0) {
          trendMessage = `Your channel got ${changePct}% more views during this time. Awesome work!`;
        } else {
          trendMessage = `Views dropped by ${Math.abs(changePct)}% compared to your typical performance.`;
        }
      } else {
        const low = Math.min(curr, prev).toLocaleString();
        const high = Math.max(curr, prev).toLocaleString();
        trendMessage = `This is within your typical range of ${low}–${high} views. Keep it up!`;
      }
    }
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center py-8 animate-pulse text-gray-500 dark:text-gray-400">
        Loading chart...
      </div>
    );
  }

  if (!metrics || metrics.every((m) => !m.views)) {
    return (
      <div className="text-center py-8 text-gray-600 dark:text-gray-400">
        You haven’t received any views in the last 28 days.
      </div>
    );
  }

  return (
    <div ref={reportRef} className="space-y-4 transition-colors duration-300">
      <div className="flex items-center justify-between">
        <div>
          <p className="text-lg font-medium">
            Your channel got <span className="font-bold">{totalViews.toLocaleString()}</span> views in the last 28 days
          </p>
          <p className="text-sm text-gray-500 dark:text-gray-400">
            Watch Time: <span className="font-semibold">{Math.round(watchTime).toLocaleString()}h</span> • Revenue: <span className="font-semibold">${revenue.toFixed(2)}</span>
          </p>
          <p className="text-sm text-gray-600 dark:text-gray-400">{trendMessage}</p>
        </div>
        <div className="flex gap-2">
          <button
            className="inline-flex items-center px-3 py-2 text-xs font-medium rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-800 hover:bg-gray-50 dark:hover:bg-gray-700 focus:outline-none disabled:opacity-50"
            onClick={handleRefresh}
            disabled={refreshing}
          >
            {refreshing ? "Refreshing..." : "Refresh"}
          </button>
          <button
            className="inline-flex items-center px-3 py-2 text-xs font-medium rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-800 hover:bg-gray-50 dark:hover:bg-gray-700 focus:outline-none disabled:opacity-50"
            onClick={handleExportCSV}
            disabled={loading}
          >
            Export CSV
          </button>
          <button
            className="inline-flex items-center px-3 py-2 text-xs font-medium rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-800 hover:bg-gray-50 dark:hover:bg-gray-700 focus:outline-none disabled:opacity-50"
            onClick={handleExportPNG}
            disabled={loading}
          >
            Export PNG
          </button>
          <button
            className="inline-flex items-center px-3 py-2 text-xs font-medium rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-800 hover:bg-gray-50 dark:hover:bg-gray-700 focus:outline-none disabled:opacity-50"
            onClick={handleSaveAsReport}
            disabled={loading}
            title="Download this chart as a printable PDF"
          >
            Save as Report
          </button>
        </div>
      </div>
      <div className="relative">
        <canvas ref={canvasRef} height="260" className="w-full bg-white dark:bg-gray-900 rounded-lg transition-colors duration-300"></canvas>
      </div>
      {canViewSpikes && spikes.length > 0 && (
        <div className="mt-4 p-3 bg-yellow-100 dark:bg-yellow-900 rounded-md text-sm text-gray-800 dark:text-gray-200">
          <p className="font-medium">
            {spikes.map(sp => sp.type === 'up' ? '🔼' : '🔽').join(' ')}
            {spikes.map(sp => ` ${sp._custom.date} (${sp._custom.views.toLocaleString()} views)`).join(' ')}
          </p>
          <p>These spikes might indicate unusual activity or data issues.</p>
        </div>
      )}
    </div>
  );
} 