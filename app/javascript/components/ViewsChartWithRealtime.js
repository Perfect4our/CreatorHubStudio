import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import "chart.js/auto";
import dataSyncManager from "../channels/data_sync_channel";

// Real-time Views Chart Component with ActionCable integration
export default function ViewsChartWithRealtime({ 
  initialMetrics, 
  summary, 
  theme, 
  multiChannelData, 
  singleChannelColor,
  userId
}) {
  const canvasRef = useRef(null);
  const chartRef = useRef(null);
  const [isLoading, setIsLoading] = useState(true);
  const [hasData, setHasData] = useState(false);
  const [error, setError] = useState(null);
  const [metrics, setMetrics] = useState(initialMetrics || []);
  const [isMounted, setIsMounted] = useState(false);
  const h = React.createElement;

  // Helper to determine current theme
  const currentTheme = theme || (document.documentElement.getAttribute('data-theme') || 'light');

  // Setup ActionCable subscription for real-time updates
  useEffect(() => {
    if (!userId) return;

    console.log('[ViewsChart] Setting up real-time data sync for user:', userId);
    
    // Subscribe to data sync manager
    dataSyncManager.subscribe(userId);

    // Register callback for views data status updates
    const handleViewsDataStatus = (data) => {
      console.log('[ViewsChart] Received views data status:', data);
      
      if (data.ready) {
        console.log('[ViewsChart] Views data is ready, fetching updated data...');
        fetchUpdatedViewsData();
      } else {
        console.log('[ViewsChart] Views data not ready yet, staying in loading state');
      }
    };

    dataSyncManager.onDataStatus('views_data_status', handleViewsDataStatus);

    // Start periodic checks for data readiness
    dataSyncManager.startPeriodicChecks(3000); // Check every 3 seconds

    // Initial status check
    setTimeout(() => {
      dataSyncManager.checkViewsData();
    }, 1000);

    // Cleanup on unmount
    return () => {
      dataSyncManager.offDataStatus('views_data_status', handleViewsDataStatus);
      dataSyncManager.stopPeriodicChecks();
    };
  }, [userId]);

  // Fetch updated views data from API
  const fetchUpdatedViewsData = async () => {
    try {
      console.log('[ViewsChart] Fetching updated views data...');
      
      const response = await fetch('/api/v1/youtube_daily_metrics');
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }
      
      const data = await response.json();
      console.log('[ViewsChart] Received updated data:', data);
      
      if (data && data.length > 0) {
        setMetrics(data);
        setHasData(true);
        setIsLoading(false);
        setError(null);
        console.log('[ViewsChart] Successfully updated with real data');
      } else {
        console.log('[ViewsChart] No data in response, continuing to wait...');
      }
    } catch (err) {
      console.error('[ViewsChart] Error fetching updated data:', err);
      setError(err.message);
    }
  };

  // Initialize chart when metrics change
  useLayoutEffect(() => {
    if (!isMounted) {
      setIsMounted(true);
      return;
    }

    console.log('[ViewsChart] Initializing chart with metrics:', metrics);
    
    // Check if we have real data (not just loading state)
    if (!isLoading && metrics && metrics.length > 0) {
      initializeChart();
    }
  }, [metrics, isLoading, currentTheme]);

  // Check initial data state
  useEffect(() => {
    if (initialMetrics && initialMetrics.length > 0) {
      console.log('[ViewsChart] Has initial data, not showing skeleton');
      setMetrics(initialMetrics);
      setHasData(true);
      setIsLoading(false);
    } else {
      console.log('[ViewsChart] No initial data, showing skeleton loader');
      setIsLoading(true);
      setHasData(false);
    }
  }, [initialMetrics]);

  const initializeChart = () => {
    if (!canvasRef.current || !metrics || metrics.length === 0) {
      console.log('[ViewsChart] Cannot initialize chart - missing canvas or data');
      return;
    }

    console.log('[ViewsChart] Creating chart with', metrics.length, 'data points');

    // Destroy existing chart
    if (chartRef.current) {
      chartRef.current.destroy();
      chartRef.current = null;
    }

    const ctx = canvasRef.current.getContext('2d');
    
    // Process metrics data
    const labels = metrics.map(metric => {
      const date = new Date(metric.analytics_date || metric.date);
      return date.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
    });

    const viewsData = metrics.map(metric => metric.views || 0);

    // Theme-based colors
    const isDark = currentTheme === 'dark';
    const primaryColor = isDark ? '#60a5fa' : '#4285f4';
    const backgroundColor = isDark ? 'rgba(96, 165, 250, 0.1)' : 'rgba(66, 133, 244, 0.1)';
    const gridColor = isDark ? 'rgba(255, 255, 255, 0.1)' : 'rgba(0, 0, 0, 0.1)';
    const textColor = isDark ? '#e5e7eb' : '#374151';

    // Create chart
    const Chart = window.Chart;
    chartRef.current = new Chart(ctx, {
      type: 'line',
      data: {
        labels: labels,
        datasets: [{
          label: 'Views',
          data: viewsData,
          borderColor: primaryColor,
          backgroundColor: backgroundColor,
          borderWidth: 2,
          fill: true,
          tension: 0.4,
          pointBackgroundColor: primaryColor,
          pointBorderColor: '#ffffff',
          pointBorderWidth: 2,
          pointRadius: 4,
          pointHoverRadius: 6
        }]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: {
            display: false
          },
          tooltip: {
            backgroundColor: isDark ? '#1f2937' : '#ffffff',
            titleColor: textColor,
            bodyColor: textColor,
            borderColor: primaryColor,
            borderWidth: 1,
            cornerRadius: 8,
            displayColors: false,
            callbacks: {
              label: (context) => `Views: ${context.parsed.y.toLocaleString()}`
            }
          }
        },
        scales: {
          x: {
            grid: {
              color: gridColor,
              drawBorder: false
            },
            ticks: {
              color: textColor,
              font: {
                size: 12
              }
            }
          },
          y: {
            grid: {
              color: gridColor,
              drawBorder: false
            },
            ticks: {
              color: textColor,
              font: {
                size: 12
              },
              callback: function(value) {
                if (value >= 1000000) {
                  return (value / 1000000).toFixed(1) + 'M';
                } else if (value >= 1000) {
                  return (value / 1000).toFixed(1) + 'K';
                }
                return value;
              }
            }
          }
        },
        interaction: {
          intersect: false,
          mode: 'index'
        },
        elements: {
          point: {
            hoverBackgroundColor: primaryColor
          }
        }
      }
    });

    console.log('[ViewsChart] Chart created successfully');
  };

  // Cleanup chart on unmount
  useEffect(() => {
    return () => {
      if (chartRef.current) {
        chartRef.current.destroy();
        chartRef.current = null;
      }
    };
  }, []);

  // Render skeleton loader while loading
  if (isLoading || !hasData) {
    return h('div', {
      className: 'skeleton-container views-chart-skeleton',
      'data-theme': currentTheme
    }, [
      h('div', { className: 'skeleton-spinner', key: 'spinner' }),
      h('div', { 
        className: 'skeleton-text', 
        key: 'text' 
      }, 'Loading views data...')
    ]);
  }

  // Render error state
  if (error) {
    return h('div', {
      className: 'skeleton-container views-chart-skeleton',
      'data-theme': currentTheme,
      style: { 
        flexDirection: 'column', 
        color: currentTheme === 'dark' ? '#ef4444' : '#dc2626' 
      }
    }, [
      h('div', { key: 'error-icon' }, '⚠️'),
      h('div', { key: 'error-text', style: { marginTop: '8px' } }, `Error loading views data: ${error}`)
    ]);
  }

  // Render chart
  return h('div', {
    style: { 
      position: 'relative', 
      height: '400px', 
      width: '100%' 
    }
  }, [
    h('canvas', {
      ref: canvasRef,
      key: 'chart-canvas',
      style: { 
        width: '100%', 
        height: '100%' 
      }
    })
  ]);
}
