import React, { useEffect, useState, useRef, useLayoutEffect } from 'react';
import { showToast } from '../utils/toast';
import { FileText, Image as ImageIcon, FileBarChart2, Download } from 'lucide-react';
import {
  LineChart,
  Line,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
  Scatter,
  ReferenceDot
} from 'recharts';

// Debounce helper
function debounce(fn, delay = 300) {
  let t; return (...args) => { clearTimeout(t); t = setTimeout(() => fn(...args), delay); }
}

const dateFmt = (dStr) => new Date(dStr + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric' });

export default function ViewsOverTimeChart({
  dataEndpoint = '/api/v1/youtube_daily_metrics',
  uploadsEndpoint = '/api/v1/videos?platform=youtube',
  refreshEndpoint = '/api/v1/youtube_daily_metrics/refresh',
  theme: initialTheme = 'light'
}) {
  const [loading, setLoading] = useState(true);
  const [metrics, setMetrics] = useState([]);
  const [uploads, setUploads] = useState([]);
  const [spikes, setSpikes] = useState([]);
  const [canViewSpikes, setCanViewSpikes] = useState(false);
  const [missingDates, setMissingDates] = useState([]);
  const [tokenExpired, setTokenExpired] = useState(false);
  const [showDataBanner, setShowDataBanner] = useState(true);
  const prevMissingRef = useRef([]);
  const [exporting, setExporting] = useState(false);
  const [showUpgrade, setShowUpgrade] = useState(false);
  const [showExportMenu, setShowExportMenu] = useState(false);
  const [theme, setTheme] = useState(initialTheme);
  const [watchTime, setWatchTime] = useState(0);
  const [revenue, setRevenue] = useState(0);
  const [subscribers, setSubscribers] = useState(0);
  const [totalViews, setTotalViews] = useState(0);
  const [prevTotalViews, setPrevTotalViews] = useState(0);
  const containerRef = useRef(null);
  // Track if we've already auto-triggered a refresh this session
  const autoRefreshTriggered = useRef(false);

  // Theme observer
  useEffect(() => {
    const getTheme = () => document.documentElement.dataset.theme === 'dark' || document.documentElement.classList.contains('dark') ? 'dark' : 'light';
    const mo = new MutationObserver(() => setTheme(getTheme()));
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme', 'class'] });
    return () => mo.disconnect();
  }, []);

  const fetchData = () => {
    setLoading(true);
    Promise.all([
      fetch(dataEndpoint).then(r => r.json()),
      fetch(uploadsEndpoint).then(r => r.json())
    ])
      .then(([metricJson, uploadJson]) => {
        if (metricJson.success) {
          const arr = metricJson.metrics || [];
          setMetrics(arr);
          // Totals if not provided (legacy)
          if (metricJson.total_watch_time == null) {
            const totalWT = arr.reduce((sum,m)=>sum+(m.watch_time||0),0);
            const totalRev = arr.reduce((sum,m)=>sum+(m.revenue||0),0);
            const totalSubs = arr.reduce((sum,m)=>sum+(m.subscribers||0),0);
            setWatchTime(totalWT);
            setRevenue(totalRev);
            setSubscribers(totalSubs);
          } else {
            setWatchTime(metricJson.total_watch_time || 0);
            setRevenue(metricJson.total_revenue || 0);
            setSubscribers(metricJson.total_subscribers || 0);
          }
          setSpikes(metricJson.spikes || []);
          setCanViewSpikes(metricJson.can_view_spikes);
          setMissingDates(metricJson.meta?.missing_dates || []);
          setTokenExpired(metricJson.meta?.token_expired);
          setTotalViews(metricJson.total_views || arr.reduce((s,m)=>s+(m.views||0),0));
          setPrevTotalViews(metricJson.prev_total_views || 0);
        }
        if (uploadJson.success) {
          setUploads(uploadJson.videos || []);
        }
      })
      .catch(e => {
        console.error('ViewsOverTimeChart fetch error', e);
        showToast('There was an issue loading analytics — we\'re retrying…', 'warn');
      })
      .finally(() => setLoading(false));
  };

  useEffect(fetchData, []);

  // Expose fetchData globally so it can be called from the refresh button
  useEffect(() => {
    window.refreshChartData = fetchData;
    return () => {
      delete window.refreshChartData;
    };
  }, []);

  // Auto refresh every 15 min if missing data or no metrics
  useEffect(() => {
    const interval = setInterval(() => {
      if (missingDates.length > 0 || metrics.length === 0) {
        fetchData();
      }
    }, 900000); // 15 min
    return () => clearInterval(interval);
  }, [missingDates, metrics]);

  // Auto-trigger refresh if missing dates are detected
  useEffect(() => {
    if (missingDates.length > 0 && !autoRefreshTriggered.current) {
      autoRefreshTriggered.current = true;
      fetch(refreshEndpoint, { method: 'POST', headers: { 'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content } })
        .then(r => {
          if (!r.ok) return r.json().then(j => { throw j; });
        })
        .catch(e => {
          if (e && e.error && e.error.includes('maximum number of refreshes')) {
            showToast('You have reached the maximum number of refreshes for today. Please try again tomorrow.', 'warn');
          } else {
            showToast('There was an issue refreshing analytics.', 'warn');
          }
        });
    }
  }, [missingDates, refreshEndpoint]);

  // Refresh handler
  const handleRefresh = () => {
    window.showGlobalLoader?.();
    fetch(refreshEndpoint, { method: 'POST', headers: { 'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content } })
      .then(() => debounce(fetchData, 1000)())
      .finally(() => {
        window.hideGlobalLoader?.();
        showToast('✅ All view data refreshed');
      });
  };

  // Detect when missing dates are filled and show toast
  useLayoutEffect(() => {
    const prev = prevMissingRef.current;
    if (prev.length && missingDates.length < prev.length) {
      const filled = prev.filter(d => !missingDates.includes(d));
      filled.forEach(d => showToast(`✅ View data for ${dateFmt(d)} has been updated!`));
    }
    prevMissingRef.current = missingDates;
  }, [missingDates]);

  // CSV export
  const exportCSV = () => {
    if (!metrics.length) return;
    const header = ['Date', 'Views', 'Watch Time (h)', 'Subscribers Gained', 'Revenue ($)'];
    const rows = metrics.map(m => {
      return [
        dateFmt(m.date),
        m.views != null ? m.views : 'N/A',
        m.watch_time != null ? m.watch_time.toFixed(1) : 'N/A',
        m.subscribers != null ? m.subscribers : 'N/A',
        m.revenue != null ? m.revenue.toFixed(2) : 'N/A'
      ];
    });
    const csv = [header, ...rows].map(r => r.join(',')).join('\n');
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob);

    const start = dateFmt(metrics[0].date).replace(/\s+/g,'-');
    const end   = dateFmt(metrics[metrics.length-1].date).replace(/\s+/g,'-');
    link.download = `channel-views-28day-${start}-to-${end}.csv`;
    link.click();
    showToast('CSV saved!');
  };

  // PNG export
  const exportPNG = async () => {
    setExporting(true);
    window.showGlobalLoader?.();
    try {
      const html2canvas = (await import('html2canvas')).default;
      if (!containerRef.current) return;
      const canvas = await html2canvas(containerRef.current, { backgroundColor: theme === 'dark' ? '#111827' : '#ffffff', scale: 2 });
      const link = document.createElement('a');
      const todayStr = new Date().toISOString().split('T')[0];
      link.download = `channel-views-chart-${todayStr}.png`;
      link.href = canvas.toDataURL();
      link.click();
      showToast('PNG downloaded');
    } finally {
      setExporting(false);
      window.hideGlobalLoader?.();
    }
  };

  // PDF export (Save as Report)
  const exportPDF = async () => {
    if (!canViewSpikes) {
      setShowUpgrade(true);
      return;
    }
    setExporting(true);
    window.showGlobalLoader?.();
    try {
      const html2canvas = (await import('html2canvas')).default;
      const { jsPDF } = await import('jspdf');
      if (!containerRef.current) return;
      const canvas = await html2canvas(containerRef.current, { backgroundColor: theme === 'dark' ? '#111827' : '#ffffff', scale: 2 });
      const imgData = canvas.toDataURL('image/png');

      const pdf = new jsPDF({ orientation: 'landscape', unit: 'px', format: [canvas.width, canvas.height + 120] });
      pdf.addImage(imgData, 'PNG', 0, 0, canvas.width, canvas.height);

      // Add branding footer
      pdf.setFontSize(10);
      pdf.setTextColor(theme === 'dark' ? '#ffffff' : '#111827');
      pdf.text('CreatorHub Studio', canvas.width - 120, canvas.height + 40);

      // Optional missing-data note
      if (missingDates.length > 0) {
        pdf.setFontSize(12);
        pdf.setTextColor('#ef4444');
        pdf.text('Some dates not yet available from YouTube', 40, canvas.height + 60);
      }

      // Save
      const start = dateFmt(metrics[0].date).replace(/\s+/g,'-');
      const end   = dateFmt(metrics[metrics.length-1].date).replace(/\s+/g,'-');
      pdf.save(`channel-report-${start}-to-${end}.pdf`);
      showToast('PDF downloaded');
    } finally {
      setExporting(false);
      window.hideGlobalLoader?.();
    }
  };

  // Prepare chart data (backend already excludes today, just sort by date)
  // Backend sends correct date range (yesterday through X days ago), no need to filter
  const chartData = metrics
    .filter(m => m.date) // Only filter out entries without dates
    .sort((a, b) => new Date(a.date) - new Date(b.date));
  // If no chart data, show a fallback message
  if (!Array.isArray(chartData) || chartData.length === 0) {
    return <p>No demo chart data available</p>;
  }

  // X-axis labels: use the date field from each metric directly
  const xLabels = chartData.map(m => dateFmt(m.date));

  // Split data into official and estimated segments for separate lines
  const officialSegments = [];
  const estimatedSegments = [];
  let currentSegment = [];
  let currentType = null;
  chartData.forEach((d, i) => {
    if (d.estimated) {
      if (currentType !== 'estimated') {
        if (currentSegment.length) {
          if (currentType === 'official') officialSegments.push([...currentSegment]);
          else estimatedSegments.push([...currentSegment]);
        }
        currentSegment = [];
        currentType = 'estimated';
      }
      currentSegment.push(d);
    } else {
      if (currentType !== 'official') {
        if (currentSegment.length) {
          if (currentType === 'official') officialSegments.push([...currentSegment]);
          else estimatedSegments.push([...currentSegment]);
        }
        currentSegment = [];
        currentType = 'official';
      }
      currentSegment.push(d);
    }
    // Push last segment
    if (i === chartData.length - 1 && currentSegment.length) {
      if (currentType === 'official') officialSegments.push([...currentSegment]);
      else estimatedSegments.push([...currentSegment]);
    }
  });

  // Upload dots mapping label→upload
  const uploadByLabel = Object.fromEntries(uploads.map(u => [dateFmt(u.date), u]));
  const spikeByLabel = Object.fromEntries(spikes.map(s => [dateFmt(s.date), s]));

  // Helper: build reference areas for spike highlights (Pro/Elite only)
  const spikeAreas = canViewSpikes ? chartData.filter(d=>spikeByLabel[d.label]).map(d=>({
    x: d.label,
    color: spikeByLabel[d.label].spike_type==='down' ? 'rgba(248,113,113,0.15)' : 'rgba(96,165,250,0.15)'
  })) : [];

  const CustomTooltip = ({ active, payload }) => {
    if (!active || !payload || !payload.length) return null;
    const p = payload[0].payload; // our data point
    if (p.status === 'pending' || p.status === 'missing') {
      return <div className="bg-white dark:bg-gray-800 text-xs p-2 rounded shadow-md border border-gray-200 dark:border-gray-700">Data not yet available.</div>;
    }

    if (p.status === 'estimated') {
      return <div className="bg-white dark:bg-gray-800 text-xs p-2 rounded shadow-md border border-gray-200 dark:border-gray-700 max-w-[220px]">
        <p className="font-semibold mb-1">{p.label}</p>
        <p>{p.views.toLocaleString()} views <span className="text-orange-500 font-semibold">(Estimated)</span></p>
        <p className="mt-1 text-gray-500">Estimated from public YouTube view count. Official data will update in 1–2 days.</p>
      </div>;
    }

    const spike = spikeByLabel[p.label];
    if (spike) {
      if (canViewSpikes) {
        const msg = spike.insight || spike.message || (spike.type==='up' ? 'Spike detected' : 'Dip detected');
        return <div className="bg-white dark:bg-gray-800 text-xs p-2 rounded shadow-md border border-gray-200 dark:border-gray-700 max-w-[220px]">
          <p className="font-semibold mb-1">{p.label}</p>
          <p>{msg}</p>
        </div>;
      }
      return <div className="bg-white dark:bg-gray-800 text-xs p-2 rounded shadow-md border border-gray-200 dark:border-gray-700 max-w-[220px]">
        <p className="font-semibold mb-1">{p.label}</p>
        <p>Upgrade to Pro to unlock AI video insights.</p>
      </div>;
    }

    // Upload info
    const upload = uploadByLabel[p.label];

    return <div className="bg-white dark:bg-neutral-900 text-xs p-2 rounded shadow-lg border border-gray-200 dark:border-gray-700 max-w-[240px]">
      <p className="font-semibold mb-1">{new Date(p.date + 'T00:00:00').toLocaleDateString(undefined, { weekday:'long', year:'numeric', month:'long', day:'numeric' })}</p>
      <p>{(p.views||0).toLocaleString()} views</p>
      {p.watch_time != null && <p>{p.watch_time.toFixed(1)} hours watch time</p>}
      {canViewSpikes && p.revenue != null && <p>${p.revenue.toFixed(2)} revenue</p>}
      {upload && (
        <div className="flex items-center gap-2 mt-2">
          <img src={upload.thumbnail_url} alt="thumbnail" className="w-24 h-14 rounded object-cover flex-shrink-0" />
          <p className="truncate text-xs max-w-[120px]">{upload.title}</p>
        </div>
      )}
    </div>;
  };

  if (window.DEBUG_VIEWS) {
    // Dev-only verbose logs
    // eslint-disable-next-line no-console
    console.log('[ViewsChart] props', { metricsCount: metrics.length, missingDates, spikes, uploads });
    // eslint-disable-next-line no-console
    console.log('[ViewsChart] chartData.dates:', chartData.map(d => d.date));
    // eslint-disable-next-line no-console
    console.log('[ViewsChart] chartData.labels:', chartData.map(d => d.label));
  }

  const AnimatedNumber = ({ value }) => {
    const [display, setDisplay] = useState(0);
    useEffect(() => {
      let start = display;
      let startTime;
      const duration = 600;
      const step = (timestamp) => {
        if (!startTime) startTime = timestamp;
        const progress = Math.min((timestamp - startTime) / duration, 1);
        const current = Math.floor(start + (value - start) * progress);
        setDisplay(current);
        if (progress < 1) requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
      // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [value]);
    return <span>{display.toLocaleString()}</span>;
  };

  const pctChange = prevTotalViews > 0 ? ((totalViews - prevTotalViews) / prevTotalViews) * 100 : null;
  const pctTextColor = pctChange == null ? 'text-gray-500' : pctChange > 3 ? 'text-green-500' : pctChange < -3 ? 'text-red-500' : 'text-gray-400';

  const ChartBody = (
    <>
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2 mb-2 w-full max-w-[1200px] mx-auto px-2 md:px-4">
        <h3 className="text-lg font-semibold">Views Over Last 28 Days</h3>
        <div className="flex flex-wrap gap-2 ml-auto relative">
          {/* Always show manual refresh button */}
          <button onClick={handleRefresh} disabled={loading || exporting} className="inline-flex items-center px-3 py-2 text-xs font-medium rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-800 hover:bg-gray-50 dark:hover:bg-gray-700 transition disabled:opacity-50">🔁 Refresh</button>

          {/* Export dropdown */}
          <button onClick={()=>setShowExportMenu(v=>!v)} disabled={loading || exporting || metrics.length===0} aria-haspopup="menu" aria-expanded={showExportMenu} aria-label="Export options" className="inline-flex items-center px-3 py-2 text-xs font-medium rounded-md border border-gray-300 dark:border-gray-600 bg-white dark:bg-gray-800 hover:bg-gray-50 dark:hover:bg-gray-700 transition disabled:opacity-50">
            <Download size={14} className="mr-1"/> Export
          </button>

          {showExportMenu && (
            <div className="absolute right-0 mt-1 w-36 bg-white dark:bg-gray-800 border border-gray-200 dark:border-gray-700 rounded shadow-lg z-10" role="menu">
              <button onClick={()=>{setShowExportMenu(false);exportCSV();}} disabled={exporting} className="flex items-center w-full px-3 py-2 text-xs hover:bg-gray-100 dark:hover:bg-gray-700 focus:outline-none" role="menuitem"><FileText size={14} className="mr-1"/> CSV</button>
              <button onClick={()=>{setShowExportMenu(false);exportPNG();}} disabled={exporting} className="flex items-center w-full px-3 py-2 text-xs hover:bg-gray-100 dark:hover:bg-gray-700 focus:outline-none" role="menuitem"><ImageIcon size={14} className="mr-1"/> PNG</button>
              <button onClick={()=>{setShowExportMenu(false);exportPDF();}} disabled={exporting} className="flex items-center w-full px-3 py-2 text-xs hover:bg-gray-100 dark:hover:bg-gray-700 focus:outline-none" role="menuitem"><FileBarChart2 size={14} className="mr-1"/> PDF</button>
            </div>
          )}
        </div>
      </div>
      <ResponsiveContainer width="100%" height={300}>
        <LineChart data={chartData} margin={{ top: 20, right: 30, left: 10, bottom: 30 }}>
          <CartesianGrid strokeDasharray="3 3" stroke={theme === 'dark' ? '#374151' : '#e5e7eb'} />
          {/* Force XAxis to use exact labels from chartData, no interval skipping */}
          <XAxis dataKey="label" tick={{ fill: theme === 'dark' ? '#e5e7eb' : '#374151', fontSize: 12 }} angle={-15} textAnchor="end" height={50} interval={0} />
          <YAxis tick={{ fill: theme === 'dark' ? '#e5e7eb' : '#374151' }} tickFormatter={(v) => v >= 1_000_000 ? v / 1_000_000 + 'M' : v >= 1_000 ? v / 1_000 + 'K' : v} />
          <Tooltip content={<CustomTooltip />} />
          {/* Spike highlight bands */}
          {spikeAreas.map((area,i)=>(
            <ReferenceDot key={`area-${i}`} x={area.x} y={0} r={0} isFront={false} fillOpacity={0}>
              <rect x={-10} y={0} width={20} height="100%" fill={area.color} />
            </ReferenceDot>
          ))}

          {/* Official (solid) segments */}
          {officialSegments.map((seg, i) => (
            <Line key={`official-${i}`} type="monotone" dataKey="safeViews" data={seg} stroke={theme === 'dark' ? '#4ade80' : '#2563eb'} dot={false} strokeWidth={2} connectNulls={false} isAnimationActive />
          ))}
          {/* Estimated (dotted) segments */}
          {estimatedSegments.map((seg, i) => (
            <Line key={`estimated-${i}`} type="monotone" dataKey="safeViews" data={seg} stroke={theme === 'dark' ? '#fbbf24' : '#f59e42'} dot={false} strokeWidth={2} connectNulls={false} isAnimationActive strokeDasharray="6 4" />
          ))}

          {/* Missing data markers */}
          <Scatter data={chartData.filter(d=>['missing','pending','errored'].includes(d.status))} fill={theme==='dark' ? '#6b7280' : '#cbd5e1'} opacity={0.6} />
          {/* Upload markers */}
          <Scatter data={chartData.filter(d => uploadByLabel[d.label])} fill={theme === 'dark' ? '#d1d5db' : '#6b7280'} shape="triangle" />
          {/* Spike markers with glow */}
          {chartData.filter(d=>spikeByLabel[d.label]).map((d,i)=>(
            <ReferenceDot key={`spike-${i}`} x={d.label} y={d.safeViews} r={6} fill={spikeByLabel[d.label]?.spike_type==='down'? '#f87171':'#60a5fa'} strokeWidth={0} isFront />
          ))}
        </LineChart>
      </ResponsiveContainer>
      {/* Legend for estimated */}
      <div className="flex items-center gap-2 mt-2 text-xs">
        <span className="inline-flex items-center"><span style={{width:24,height:2,display:'inline-block',borderBottom:'2px solid',borderColor:theme==='dark'?'#4ade80':'#2563eb',marginRight:4}}></span>Official (YouTube Analytics API)</span>
        <span className="inline-flex items-center"><span style={{width:24,height:2,display:'inline-block',borderBottom:'2px dashed',borderColor:theme==='dark'?'#fbbf24':'#f59e42',marginRight:4}}></span><span className="text-orange-500 font-semibold">Estimated (Data API)</span> <span className="ml-1 text-gray-400">Hover for details</span></span>
      </div>
      {missingDates.length > 0 && (
        <p className="text-xs text-gray-500 dark:text-gray-400 mt-1">
          Data isn’t available yet for {missingDates.map(d=>dateFmt(d)).join(', ')} — this usually updates within 24–48 hours.
        </p>
      )}
      {/* KPI block */}
      <div className="text-sm text-gray-700 dark:text-gray-300 mt-1 flex flex-wrap gap-x-4 gap-y-1">
        <span className="relative group cursor-help">Views:
          {' '}<strong><AnimatedNumber value={totalViews} /></strong>
          <span className="absolute left-0 -translate-y-full opacity-0 group-hover:opacity-100 transition text-xs bg-white dark:bg-gray-800 border border-gray-200 dark:border-gray-700 p-1 rounded shadow">Aggregated total across the last 28 days</span>
        </span>
        <span>Watch Time: <strong><AnimatedNumber value={Math.round(watchTime)} />h</strong></span>
        <span>Subs Gained: <strong><AnimatedNumber value={subscribers} /></strong></span>
        {canViewSpikes && <span>Revenue: <strong>${revenue.toFixed(2)}</strong></span>}
      </div>

      {/* Trend indicator */}
      {pctChange != null && (
        <div className={`text-sm font-medium mt-0.5 transition-opacity duration-500 ${pctTextColor}`}
             style={{ opacity: loading ? 0 : 1 }}>
          {pctChange > 3 && '▲'}{pctChange < -3 && '▼'}
          {Math.abs(pctChange).toFixed(1)}% {pctChange > 3 ? 'increase' : pctChange < -3 ? 'decrease' : 'change'} compared to previous period
        </div>
      )}

      {/* Daily stats table (optional dev) */}
      {chartData.length > 0 && window.DEBUG_VIEWS && (
        <table className="mt-4 w-full text-xs text-left text-gray-600 dark:text-gray-400 border-t border-gray-200 dark:border-gray-700">
          <thead>
            <tr>
              <th className="py-1">Date</th>
              <th className="py-1">Views</th>
              <th className="py-1">Status</th>
            </tr>
          </thead>
          <tbody>
            {chartData.map(d => (
              <tr key={d.date} className="border-t border-gray-100 dark:border-gray-800">
                <td className="py-1">{d.label}</td>
                <td className="py-1">{d.views != null ? d.views.toLocaleString() : '—'}</td>
                <td className="py-1 text-xs">{d.status}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </>
  );

  return (
    <div className="space-y-2 w-full max-w-full mx-auto" ref={containerRef} onClick={()=>setShowExportMenu(false)} aria-label={`Views over time from ${dateFmt(metrics[0]?.date ?? new Date())} to ${dateFmt(metrics[metrics.length-1]?.date ?? new Date())}`}>
      {/* Responsive wrapper for horizontal scroll on small screens */}
      <div className="overflow-x-auto p-2 -mx-2">

      <div className="space-y-2 max-w-[1200px] mx-auto">
      {loading ? (
        <div className="h-[340px] bg-gray-100 dark:bg-gray-800 animate-pulse rounded-md flex items-center justify-center text-gray-400">Loading chart…</div>
      ) : (
        ChartBody
      )}
      {metrics.length === 0 && !loading && (
        <p className="text-center text-sm text-gray-500 dark:text-gray-400 my-8">We’re waiting on YouTube to report today’s data.</p>
      )}

      {window.DEBUG_VIEWS && (
        <div className="mt-2 space-x-2">
          <button onClick={()=>window.showGlobalLoader?.()} className="px-2 py-1 text-xs bg-gray-200 rounded">Show Loader</button>
          <button onClick={()=>window.hideGlobalLoader?.()} className="px-2 py-1 text-xs bg-gray-200 rounded">Hide Loader</button>
          <button onClick={handleRefresh} className="px-2 py-1 text-xs bg-gray-200 rounded">Force Recheck Missing Days</button>
        </div>
      )}

      {window.DEBUG_VIEWS && (
        <div className="fixed bottom-4 right-4 bg-white/80 dark:bg-neutral-900/80 backdrop-blur-md border border-gray-300 dark:border-gray-700 rounded-lg shadow-lg p-4 text-xs z-[1000] max-w-xs space-y-1">
          <p className="font-semibold">Debug Panel</p>
          <p>Date range: {metrics[0]?dateFmt(metrics[0].date):'—'} – {metrics[metrics.length-1]?dateFmt(metrics[metrics.length-1].date):'—'}</p>
          <p>Total days fetched: {metrics.length}</p>
          <p>Missing days: {missingDates.length}</p>
          <p>Last refresh: {new Date().toLocaleTimeString()}</p>
          {tokenExpired && <p className="text-red-500">Token expired!</p>}
          <button onClick={()=>{handleRefresh();showToast('Manual refresh triggered');}} className="mt-1 px-2 py-1 bg-indigo-600 text-white rounded">Force Refresh</button>
        </div>
      )}

      {/* Upgrade modal */}
      {showUpgrade && (
        <div className="fixed inset-0 bg-black/40 backdrop-blur-sm flex items-center justify-center z-[1001]" onClick={()=>setShowUpgrade(false)}>
          <div className="bg-white dark:bg-gray-800 rounded-lg p-6 max-w-sm text-center shadow-lg" onClick={e=>e.stopPropagation()}>
            <h4 className="text-lg font-semibold mb-2">Upgrade to Pro</h4>
            <p className="text-sm text-gray-600 dark:text-gray-300 mb-4">Save branded PDF reports and unlock AI insights by upgrading to Pro.</p>
            <a href="/pricing" className="inline-block px-4 py-2 bg-indigo-600 text-white rounded hover:bg-indigo-700">View Pricing</a>
          </div>
        </div>
      )}

      {showDataBanner && missingDates.length > 0 && (
        <div className="mt-2 px-4 py-2 bg-yellow-50 dark:bg-yellow-900/40 text-yellow-800 dark:text-yellow-100 rounded text-sm flex items-center justify-between">
          <span>Some view data may be incomplete. YouTube hasn’t released it yet.</span>
          <button onClick={()=>setShowDataBanner(false)} aria-label="Dismiss" className="ml-2 text-yellow-800 dark:text-yellow-100">✕</button>
        </div>
      )}

      {tokenExpired && (
        <div className="mt-2 px-4 py-2 bg-yellow-50 dark:bg-yellow-900/40 text-yellow-800 dark:text-yellow-100 rounded text-sm">
          ⚠️ We lost access to your YouTube data. Please <a href="/settings" className="underline">reconnect your channel</a>.
        </div>
      )}
    </div>
    </div>
    </div>
  );
} 