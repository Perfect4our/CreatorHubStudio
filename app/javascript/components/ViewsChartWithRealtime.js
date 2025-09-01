import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import "chart.js/auto";
import dataSyncManager from "channels/data_sync_channel";

// Smart Progressive Loading Views Chart Component - PHASE 2 INSTANT LOADING
// Features: Cache-first loading, progressive updates, smart timeout protection
// Eliminates loading spinners with instant data display and background refresh
export default function ViewsChartWithRealtime({ 
  initialMetrics, 
  summary, 
  theme, 
  multiChannelData, 
  singleChannelColor,
  userId,
  forceInitialLoading = false,
  usingCachedData = false,
  cacheTimestamp = null
}) {
  const canvasRef = useRef(null);
  const chartRef = useRef(null);
  const [error, setError] = useState(null);
  const [isMounted, setIsMounted] = useState(false);
  const [isUpdating, setIsUpdating] = useState(false);
  const [isInitialLoading, setIsInitialLoading] = useState(forceInitialLoading);
  const [isBackgroundRefreshing, setIsBackgroundRefreshing] = useState(false);
  const [dataFreshness, setDataFreshness] = useState(usingCachedData ? 'cached' : 'fresh');
  const h = React.createElement;
  
  // INSTANT LOADING: Always use provided data immediately (cached or fresh)
  const [metrics, setMetrics] = useState(initialMetrics || []);
  
  // Track cache age for user feedback
  const cacheAge = cacheTimestamp ? Math.round((Date.now() - new Date(cacheTimestamp).getTime()) / 60000) : 0;

  // Helper to determine current theme
  const currentTheme = theme || (document.documentElement.getAttribute('data-theme') || 'light');

  // SMART RACE CONDITION FIX: Check if data is already available immediately
  const checkForExistingData = async () => {
    if (!isInitialLoading) return; // Only check if we're in initial loading state
    
    try {
      console.log('[ViewsChart] 🕵️ RACE CONDITION FIX: Checking if data already exists...');
      
      const response = await fetch('/api/v1/analytics?period=last_28', {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.getAttribute('content')
        }
      });
      
      if (response.ok) {
        const data = await response.json();
        console.log('[ViewsChart] 🕵️ Data check result:', data.chart_data?.length || 0, 'points');
        
        if (data.success && data.chart_data && Array.isArray(data.chart_data) && data.chart_data.length > 0) {
          // SMART: Check if data has real views (not just zeros from stale cache)
          const hasRealViews = data.chart_data.some(point => (point.views || 0) > 0);
          const totalViews = data.chart_data.reduce((sum, point) => sum + (point.views || 0), 0);
          
          console.log('[ViewsChart] 🕵️ Data analysis:', {
            points: data.chart_data.length,
            hasRealViews,
            totalViews,
            sample: data.chart_data.slice(0, 3).map(p => ({ date: p.date, views: p.views }))
          });
          
          if (hasRealViews && totalViews > 0) {
            console.log('[ViewsChart] 🎉 RACE CONDITION DETECTED! Real data already exists - clearing loading state');
          setMetrics(data.chart_data);
            setIsInitialLoading(false);
          setError(null);
          } else {
            console.log('[ViewsChart] 🕵️ Found data but all views are 0 - keeping loading state (reconnect scenario)');
          }
        } else {
          console.log('[ViewsChart] 🕵️ No data yet - keeping loading state and waiting for job completion');
        }
      } else {
        console.log('[ViewsChart] 🕵️ API request failed - likely no active subscriptions yet');
        // If API fails due to no subscriptions, retry in a few seconds
        setTimeout(checkForExistingData, 3000);
      }
    } catch (error) {
      console.log('[ViewsChart] 🕵️ Data check failed (expected during initial sync):', error.message);
      // Keep loading state - this is expected when jobs haven't run yet
    }
  };

  // Set up ActionCable to listen for job completion (auto-updates) + SMART DATA CHECK
  useEffect(() => {
    if (forceInitialLoading) {
      console.log('[ViewsChart] 🔄 INITIAL SYNC MODE: Forcing loading state until jobs complete');
      console.log('[ViewsChart] 📊 Waiting for initial data sync...');
      
      // SMART: Check immediately if data is already there (race condition fix)
      setTimeout(() => {
        checkForExistingData();
      }, 100); // Small delay to let ActionCable connect first
      
    } else {
      console.log('[ViewsChart] 🎯 HYBRID MODE: Using Rails data immediately');
      console.log('[ViewsChart] 📊 Initial metrics:', (initialMetrics || []).length, 'points');
    }
    
    if (userId) {
      console.log('[ViewsChart] 🔌 Setting up ActionCable job listeners...');
      setupJobCompletionListener();
    }
  }, [userId, forceInitialLoading]);

  // Smart ActionCable listener for Phase 2 job system
  const setupJobCompletionListener = () => {
    try {
      dataSyncManager.subscribe(userId);
      
      // Handle sync status updates from SmartJobManager
      const handleSyncStatus = (data) => {
        console.log('[ViewsChart] 🚀 Sync status update:', data);
        
        switch (data.status) {
          case 'started':
            console.log('[ViewsChart] 🔄 Smart job sync started for', data.subscription_count, 'subscriptions');
            if (isInitialLoading) {
              setIsUpdating(true);
            } else {
              setIsBackgroundRefreshing(true);
            }
            break;
            
          case 'completed':
            console.log('[ViewsChart] ✅ All smart jobs completed - refreshing data');
            refreshChartData();
            setIsInitialLoading(false);
            setIsUpdating(false);
            setIsBackgroundRefreshing(false);
            setDataFreshness('fresh');
            break;
        }
      };
      
      // Handle individual subscription completion
      const handleSubscriptionComplete = (data) => {
        console.log('[ViewsChart] 📊 Subscription completed:', data.subscription_id);
        // For multi-channel setups, refresh incrementally
        if (multiChannelData && Object.keys(multiChannelData).length > 1) {
          refreshChartData();
        }
      };
      
      // Handle cache refresh completion
      const handleCacheRefresh = (data) => {
        console.log('[ViewsChart] 💾 Cache refreshed in background');
        setIsBackgroundRefreshing(false);
        setDataFreshness('fresh');
        // Optionally refresh chart with new cached data
        refreshChartData();
      };
      
      // Legacy job completion support
      const handleJobCompletion = (data) => {
        console.log('[ViewsChart] 🔔 Legacy job completed:', data);
        
        if (data.job_type === 'fetch_youtube_analytics' && data.status === 'success') {
          console.log('[ViewsChart] ✅ Analytics job completed - refreshing chart data...');
          refreshChartData();
        }
      };
      
      // Register all event handlers
      dataSyncManager.onDataStatus('sync_status_update', handleSyncStatus);
      dataSyncManager.onDataStatus('subscription_complete', handleSubscriptionComplete);
      dataSyncManager.onDataStatus('cache_refreshed', handleCacheRefresh);
      dataSyncManager.onDataStatus('job_completed', handleJobCompletion);
      dataSyncManager.onDataStatus('analytics_job_completed', handleJobCompletion);
      
    } catch (error) {
      console.error('[ViewsChart] ActionCable setup failed:', error);
    }
  };

  // Smart refresh function with timeout protection and progressive loading
  const refreshChartData = async () => {
    try {
      setIsUpdating(true);
      console.log('[ViewsChart] 🔄 Smart refresh: fetching latest data...');
      
      // TIMEOUT PROTECTION: 15-second timeout for API requests
      const controller = new AbortController();
      const timeoutId = setTimeout(() => controller.abort(), 15000);
      
      const response = await fetch('/api/v1/analytics?period=last_28', {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.getAttribute('content')
        },
        signal: controller.signal
      });
      
      clearTimeout(timeoutId);
      
      if (response.ok) {
        const data = await response.json();
        console.log('[ViewsChart] ✅ Fresh data received:', data.chart_data?.length || 0, 'points');
        
        if (data.success && data.chart_data && Array.isArray(data.chart_data)) {
          // PROGRESSIVE LOADING: Always update if we have data
          if (data.chart_data.length > 0) {
            console.log('[ViewsChart] 📊 Progressive update: applying fresh data');
            setMetrics(data.chart_data);
            setError(null);
            setDataFreshness('fresh');
            
            // Clear loading states
            setIsInitialLoading(false);
            setIsUpdating(false);
            setIsBackgroundRefreshing(false);
          } else {
            console.log('[ViewsChart] ⚠️ Empty data received - keeping current state');
          }
        } else {
          console.warn('[ViewsChart] ⚠️ Invalid response format, keeping current data');
        }
      } else {
        console.warn('[ViewsChart] ⚠️ API request failed (HTTP', response.status, '), keeping current data');
        setError(`Failed to fetch data (HTTP ${response.status})`);
      }
    } catch (error) {
      console.error('[ViewsChart] ❌ Refresh failed:', error);
      // Keep current data on error
    } finally {
      setIsUpdating(false);
    }
  };

  // Mount handling
  useEffect(() => {
    setIsMounted(true);
  }, []);

  useLayoutEffect(() => {
    setIsMounted(true);
    console.log('ViewsChart received metrics:', metrics);
    console.log('ViewsChart received summary:', summary);
    
    // Simple data check - either we have single-channel metrics OR multi-channel data
    const isMultiChannelMode = multiChannelData && multiChannelData.type === 'multi_channel' && multiChannelData.channels;
    const hasSingleChannelData = metrics && metrics.length > 0;
    
    if (!isMultiChannelMode && !hasSingleChannelData) {
      console.log('ViewsChart: No data available, showing empty state');
      return;
    }
    
    console.log('ViewsChart: Rendering mode - Multi-channel:', isMultiChannelMode, 'Single-channel:', hasSingleChannelData);
    
    // Prepare chart data based on mode
    let chartMetrics = [];
    
    if (isMultiChannelMode) {
      console.log('📊 Multi-channel mode: Processing channel data');
      console.log('📊 Available channels:', Object.keys(multiChannelData.channels));
      
      // Use the aggregated data for chart structure and labels
      chartMetrics = multiChannelData.aggregated || [];
      console.log('📊 Using aggregated data for chart structure:', chartMetrics.length, 'points');
    } else {
      console.log('📊 Single-channel mode: Processing metrics array');
      
      // Process single-channel metrics
      if (Array.isArray(metrics) && metrics.length > 0) {
        chartMetrics = metrics.map(m => ({
          date: m.analytics_date || m.date || m.day,
          views: m.views ?? m.total_views ?? m.daily_views ?? 0,
          estimated: m.estimated || m.is_estimated,
        })).filter(m => m.date && m.views !== undefined);
      }
    }

    console.log('📊 Final chart metrics:', chartMetrics.length, 'points');

    // Check if we have usable data
    if (!chartMetrics || chartMetrics.length === 0) {
      console.log('📊 No usable data for chart');
      setError('No chart data available');
      return;
    }

    let isMountedInner = true;

    // Add a small delay to ensure the canvas ref is available
    const initChart = () => {
      if (!canvasRef.current) {
        console.warn('Canvas ref not available, retrying...');
        setTimeout(() => {
          if (isMountedInner && canvasRef.current) {
            buildChart();
          } else if (isMountedInner) {
            console.error('Canvas ref still not available after retry');
            setError('Chart initialization failed');
          }
        }, 100);
        return;
      }
      buildChart();
    };

    const buildChart = async () => {
      try {
        setError(null);

        const ChartLib = (await import("chart.js/auto")).default;

        if (!isMountedInner || !canvasRef.current) return;

        // Use single-channel color if provided, otherwise use theme colors
        console.log('🎨 ViewsChart theme received:', currentTheme);
        console.log('🎨 Single channel color:', singleChannelColor);
        const baseColor = singleChannelColor ? singleChannelColor.primary : (currentTheme === 'dark' ? '#0ea5e9' : '#2563eb');
        const estimatedColor = singleChannelColor ? singleChannelColor.estimated : (currentTheme === 'dark' ? '#22c55e' : '#ea580c');
        console.log('🎨 Colors selected:', { baseColor, estimatedColor, theme: currentTheme });
        
        // Convert hex to rgba for gradients
        const hexToRgba = (hex, opacity) => {
          const r = parseInt(hex.slice(1, 3), 16);
          const g = parseInt(hex.slice(3, 5), 16);
          const b = parseInt(hex.slice(5, 7), 16);
          return `rgba(${r}, ${g}, ${b}, ${opacity})`;
        };

        const colors = {
          text: currentTheme === 'dark' ? '#ffffff' : '#374151',
          grid: currentTheme === 'dark' ? 'rgba(255,255,255,0.2)' : 'rgba(209,213,219,0.4)',
          primaryBorder: baseColor,
          primaryFillStart: hexToRgba(baseColor, 0.3),
          primaryFillEnd: hexToRgba(baseColor, 0.0),
          estimatedBorder: estimatedColor,
          tooltipBg: currentTheme === 'dark' ? '#1f2937' : '#ffffff',
          spikeUp: 'rgba(34, 197, 94, 0.9)',
          spikeDown: 'rgba(239, 68, 68, 0.9)',
        };

        const ctx = canvasRef.current.getContext("2d");
        if (!ctx) {
          console.error('Failed to get canvas context');
          setError('Failed to initialize chart context');
          return;
        }

        // Build gradient for area fill
        const gradient = ctx.createLinearGradient(0, 0, 0, canvasRef.current.height);
        gradient.addColorStop(0, colors.primaryFillStart);
        gradient.addColorStop(1, colors.primaryFillEnd);

        // Destroy existing chart
        if (chartRef.current) {
          chartRef.current.destroy();
          chartRef.current = null;
        }

        // Process data and create labels
        const labels = chartMetrics.map(m => {
          try {
            const date = m.date || m.tracked_date;
            const parsedDate = new Date(date + 'T00:00:00');
            return parsedDate.toLocaleDateString(undefined, { month: "short", day: "numeric" });
          } catch (e) {
            console.warn('Date parsing error:', e, m);
            return m.date || 'Unknown';
          }
        });

        const datasets = [];

        // Create datasets based on mode
        if (isMultiChannelMode) {
          console.log('🎨 Creating multi-channel datasets');
          
          // Create one dataset per channel
          Object.entries(multiChannelData.channels).forEach(([channelName, channelInfo]) => {
            const channelData = channelInfo.data || [];
            const channelColors = channelInfo.colors || { primary: '#6b7280' };
            
            console.log(`🎨 Processing channel: ${channelName}`);
            console.log(`🎨   - Data points: ${channelData.length}`);
            console.log(`🎨   - Color: ${channelColors.primary}`);
            console.log(`🎨   - Total views: ${channelData.reduce((sum, p) => sum + (p.views || 0), 0)}`);
            
            // Create chart data points for this channel
            const chartData = channelData.map((point, index) => ({
              x: index,
              y: point.views || 0
            }));
            
            if (chartData.length > 0) {
              datasets.push({
                label: channelName,
                data: chartData,
                borderColor: channelColors.primary,
                backgroundColor: 'transparent',
                fill: false,
                tension: 0.1,
                pointRadius: 3,
                pointHoverRadius: 6,
                borderWidth: 3,
                spanGaps: true
              });
              
              console.log(`🎨 ✅ Created dataset for ${channelName} with ${chartData.length} points`);
            }
          });
          
          console.log(`🎨 Total datasets created: ${datasets.length}`);
          
        } else {
          console.log('🎨 Creating single-channel datasets');
          
          // Single-channel logic with official/estimated data support
          const officialData = [];
          const estimatedData = [];
          let lastOfficialIndex = -1;
          let lastOfficialValue = null;
          
          // Process each data point
          chartMetrics.forEach((m, index) => {
            const views = m.views || 0;
            const isEstimated = m.estimated === true || m.estimated === 'true';
            
            if (isEstimated) {
              officialData.push({ x: index, y: null });
              estimatedData.push({ x: index, y: views });
            } else {
              officialData.push({ x: index, y: views });
              estimatedData.push({ x: index, y: null });
              lastOfficialIndex = index;
              lastOfficialValue = views;
            }
          });
          
          // Add connection point for visual continuity
          if (lastOfficialIndex >= 0 && lastOfficialValue !== null) {
            estimatedData[lastOfficialIndex] = { x: lastOfficialIndex, y: lastOfficialValue };
          }

          // Create datasets
          if (officialData.some(d => d.y !== null)) {
            datasets.push({
              label: "Official Views",
              data: officialData,
              borderColor: colors.primaryBorder,
              backgroundColor: gradient,
              fill: true,
              tension: 0.1,
              pointRadius: 0,
              pointHoverRadius: 8,
              spanGaps: true,
              borderWidth: 2
            });
          }

          if (estimatedData.some(d => d.y !== null)) {
            datasets.push({
              label: "Estimated Views",
              data: estimatedData,
              borderColor: colors.estimatedBorder,
              backgroundColor: 'transparent',
              borderDash: [8, 4],
              borderWidth: 2.5,
              fill: false,
              tension: 0.1,
              pointRadius: 0,
              pointHoverRadius: 8,
              spanGaps: true
            });
          }
        }

        console.log('📊 Final datasets count:', datasets.length);

        // Fallback: single dataset if no estimated/official distinction
        if (datasets.length === 0) {
          console.warn('❌ No datasets created - using fallback');
          const viewsData = chartMetrics.map(m => m.views || m.total_views || 0);
          datasets.push({
            label: "Views",
            data: viewsData,
            borderColor: colors.primaryBorder,
            backgroundColor: gradient,
            fill: true,
            tension: 0.1,
            pointRadius: 0,
            pointHoverRadius: 8,
          });
        }

        // Add spikes if available
        if (summary?.can_view_spikes && summary?.spikes?.length) {
          datasets.push({
            type: "scatter",
            label: "Spikes",
            data: summary.spikes.map(spike => {
              const idx = chartMetrics.findIndex(m => (m.date || m.tracked_date) === spike.date);
              if (idx !== -1) {
                const views = chartMetrics[idx].views || chartMetrics[idx].total_views || 0;
                return { x: idx, y: views, _custom: spike };
              }
              return null;
            }).filter(Boolean),
            pointBackgroundColor: (ctx) => (ctx.raw?._custom?.type === 'up' ? colors.spikeUp : colors.spikeDown),
            pointRadius: 6,
            pointHoverRadius: 8,
          });
        }

        if (!isMountedInner || !canvasRef.current) return;

        console.log('Creating chart with datasets:', datasets.length);

        chartRef.current = new ChartLib(ctx, {
          type: "line",
          data: { labels, datasets },
          options: {
            responsive: true,
            maintainAspectRatio: false,
            interaction: {
              intersect: false,
              mode: 'index',
              axis: 'x'
            },
            elements: {
              point: {
                borderWidth: 0,
                radius: 0,
                hoverRadius: 6,
                hoverBorderWidth: 2
              }
            },
            layout: {
              padding: 0
            },
            // Ensure no border radius on the chart
            borderRadius: 0,
            plugins: {
              legend: {
                display: datasets.length > 1,
                position: 'bottom',
                labels: {
                  usePointStyle: true,
                  pointStyle: 'line',
                  padding: 20
                }
              },
              tooltip: {
                enabled: true,
                backgroundColor: colors.tooltipBg,
                titleColor: colors.text,
                bodyColor: colors.text,
                borderColor: colors.grid,
                borderWidth: 1,
                position: 'nearest',
                caretPadding: 10,
                displayColors: true,
                filter: function(tooltipItem) {
                  // Hide estimated dataset tooltip for connection points
                  if (tooltipItem.dataset.label === 'Estimated Views') {
                    const dataPoint = tooltipItem.dataset.data[tooltipItem.dataIndex];
                    if (dataPoint && dataPoint.isOriginalEstimated === false) {
                      return false;
                    }
                  }
                  return true;
                },
                callbacks: {
                  title: (c) => {
                    try {
                      if (c[0]?.dataset?.label === 'Spikes') {
                        return c[0]?.raw?._custom?.type === 'up' ? '📈 View Spike' : '📉 View Drop';
                      }
                      const index = c[0]?.dataIndex;
                      if (index !== undefined && chartMetrics[index]) {
                        const date = chartMetrics[index].date || chartMetrics[index].tracked_date;
                        const parsedDate = new Date(date + 'T00:00:00');
                        return parsedDate.toLocaleDateString(undefined, { 
                          weekday: 'long',
                          year: 'numeric', 
                          month: 'long', 
                          day: 'numeric' 
                        });
                      }
                      return '';
                    } catch (e) {
                      return '';
                    }
                  },
                  label: (c) => {
                    try {
                      if (c.dataset?.label === 'Spikes') {
                        return `Spike: ${c.raw?._custom?.message || 'View change detected'}`;
                      }
                      const value = c.parsed?.y || c.raw?.y || 0;
                      const isEstimated = c.dataset?.label?.includes('Estimated');
                      return `${value.toLocaleString()} views${isEstimated ? ' (estimated)' : ''}`;
                    } catch (e) {
                      return `${c.formattedValue} views`;
                    }
                  },
                  afterLabel: (c) => {
                    try {
                      if (c.dataset?.label === 'Spikes') {
                        return c.raw?._custom?.insight;
                      }
                      const index = c.dataIndex;
                      if (index !== undefined && chartMetrics[index]?.estimated) {
                        return 'Estimated from public data';
                      }
                      return null;
                    } catch (e) {
                      return null;
                    }
                  }
                },
              },
            },
            onHover: (event, elements) => {
              canvasRef.current.style.cursor = 'crosshair';
            },
            scales: {
              y: {
                beginAtZero: true,
                ticks: { 
                  color: colors.text, 
                  callback: (v) => (v >= 1e6 ? `${(v/1e6).toFixed(1)}M` : v >= 1e3 ? `${(v/1e3).toFixed(1)}K` : v) 
                },
                grid: { color: colors.grid, borderWidth: 0 },
              },
              x: { 
                ticks: {
                  color: colors.text,
                  maxTicksLimit: 8,
                  autoSkip: true,
                  autoSkipPadding: 10
                  },
                grid: { display: false }, 
                title: { display: false } 
              },
            },
          },
        });

        console.log('Chart created successfully with', chartMetrics.length, 'data points');
        setError(null);
        
        // Ensure canvas is visible after chart creation
        if (canvasRef.current) {
          canvasRef.current.style.visibility = 'visible';
          console.log('Canvas visibility set to visible');
        }
      } catch (error) {
        console.error("Failed to build chart", error);
        setError(error.message);
      }
    };

    // Start initialization after layout to ensure DOM is committed
    initChart();

    return () => {
      isMountedInner = false;
      if (chartRef.current) {
          chartRef.current.destroy();
          chartRef.current = null;
      }
    };
  }, [metrics, currentTheme, summary, multiChannelData, singleChannelColor]);

  // Simplified render function - HYBRID APPROACH
  const containerStyle = { position: 'relative', height: '340px' };
  const overlayStyle = {
    position: 'absolute', top: 0, left: 0, right: 0, bottom: 0,
    display: 'flex', alignItems: 'center', justifyContent: 'center',
    backgroundColor: currentTheme === 'dark' ? 'rgba(17, 24, 39, 0.95)' : 'rgba(248, 250, 252, 0.95)',
    zIndex: 1
  };

  return (
    h('div', { style: containerStyle, key: 'chart-wrapper' }, [
      // Render canvas - hide during initial loading
      h('canvas', { 
        ref: canvasRef, 
        key: 'chart-canvas', 
        style: { 
          width: '100%', 
          height: '100%',
          opacity: isInitialLoading ? 0 : (isUpdating ? 0.7 : 1),
          transition: 'opacity 0.3s ease',
          visibility: isInitialLoading ? 'hidden' : 'visible'
        } 
      }),

      // Full loading overlay for initial sync (only when no cached data)
      isInitialLoading && !usingCachedData && h('div', { style: overlayStyle, key: 'initial-loading' }, [
        h('div', { style: { textAlign: 'center' } }, [
          h('div', {
            style: {
              width: '40px',
              height: '40px',
              border: `4px solid ${currentTheme === 'dark' ? 'rgba(148, 163, 184, 0.3)' : 'rgba(107, 114, 128, 0.3)'}`,
              borderTop: `4px solid ${currentTheme === 'dark' ? '#0ea5e9' : '#2563eb'}`,
              borderRadius: '50%',
              animation: 'spin 1s linear infinite',
              margin: '0 auto 16px'
            }
          }),
          h('p', { 
            style: { 
              margin: 0, 
              color: currentTheme === 'dark' ? '#94a3b8' : '#6b7280',
              fontSize: '16px',
              fontWeight: '500'
            } 
          }, 'Loading your data...')
        ])
      ]),
      
      // Cache status indicator (when using cached data)
      usingCachedData && h('div', {
        style: {
          position: 'absolute',
          top: '12px',
          left: '12px',
          display: 'flex',
          alignItems: 'center',
          gap: '6px',
          padding: '6px 10px',
          background: currentTheme === 'dark' ? 'rgba(51, 65, 85, 0.9)' : 'rgba(255, 255, 255, 0.9)',
          borderRadius: '4px',
          fontSize: '12px',
          color: currentTheme === 'dark' ? '#94a3b8' : '#6b7280',
          zIndex: 2,
          border: `1px solid ${currentTheme === 'dark' ? 'rgba(148, 163, 184, 0.2)' : 'rgba(107, 114, 128, 0.2)'}`
        },
        key: 'cache-status'
      }, [
        h('span', { style: { fontSize: '10px' } }, '💾'),
        h('span', {}, `Cached data (${cacheAge}m ago)`)
      ]),

      // Error overlay (only for critical errors)
      error && h('div', { style: { ...overlayStyle, backgroundColor: 'rgba(248, 250, 252, 0.95)' }, key: 'chart-error' }, [
        h('div', { style: { textAlign: 'center' } }, [
          h('div', { style: { fontSize: '2rem', marginBottom: '8px' } }, '⚠️'),
          h('p', { style: { margin: 0, color: '#6b7280' } }, `Chart error: ${error}`)
        ])
      ]),

      // Smart update indicator (shows different states)
      (isUpdating || isBackgroundRefreshing) && h('div', { 
        style: { 
          position: 'absolute',
          top: '16px',
          right: '16px',
          display: 'flex',
          alignItems: 'center',
          gap: '8px',
          padding: '8px 12px',
          background: currentTheme === 'dark' ? 'rgba(51, 65, 85, 0.9)' : 'rgba(255, 255, 255, 0.9)',
          borderRadius: '6px',
          fontSize: '14px',
          color: currentTheme === 'dark' ? '#94a3b8' : '#6b7280',
          zIndex: 2,
          border: `1px solid ${currentTheme === 'dark' ? 'rgba(148, 163, 184, 0.2)' : 'rgba(107, 114, 128, 0.2)'}`
        }, 
        key: 'chart-updating' 
      }, [
        h('div', {
          style: {
            width: '12px',
            height: '12px',
            border: `2px solid ${currentTheme === 'dark' ? 'rgba(148, 163, 184, 0.3)' : 'rgba(107, 114, 128, 0.3)'}`,
            borderTop: `2px solid ${currentTheme === 'dark' ? '#0ea5e9' : '#2563eb'}`,
            borderRadius: '50%',
            animation: 'spin 1s linear infinite'
          }
        }),
        h('span', {}, isBackgroundRefreshing ? 'Refreshing...' : 'Updating...')
      ])
    ])
  );
}

// Add CSS animations
if (typeof document !== 'undefined') {
  const style = document.createElement('style');
  style.textContent = `
    @keyframes chart-pulse {
      0%, 100% { transform: scaleY(1); opacity: 0.7; }
      50% { transform: scaleY(1.2); opacity: 1; }
    }
    @keyframes shimmer {
      0% { left: -100%; }
      100% { left: 100%; }
    }
    @keyframes spin {
      0% { transform: rotate(0deg); }
      100% { transform: rotate(360deg); }
    }
  `;
  document.head.appendChild(style);
}