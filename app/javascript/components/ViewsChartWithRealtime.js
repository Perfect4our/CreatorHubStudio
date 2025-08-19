import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import "chart.js/auto";
import dataSyncManager from "channels/data_sync_channel";

// Simplified Real-time Views Chart Component - HYBRID APPROACH WITH RACE CONDITION FIX
// Uses Rails data immediately, auto-updates via ActionCable job completion
// SMART: Detects if jobs have already completed before dashboard connected
export default function ViewsChartWithRealtime({ 
  initialMetrics, 
  summary, 
  theme, 
  multiChannelData, 
  singleChannelColor,
  userId,
  forceInitialLoading = false
}) {
  const canvasRef = useRef(null);
  const chartRef = useRef(null);
  const [error, setError] = useState(null);
  const [isMounted, setIsMounted] = useState(false);
  const [isUpdating, setIsUpdating] = useState(false);
  const [isInitialLoading, setIsInitialLoading] = useState(forceInitialLoading);
  const h = React.createElement;
  
  // Use Rails data immediately - UNLESS initial sync is needed!
  const [metrics, setMetrics] = useState(forceInitialLoading ? [] : (initialMetrics || []));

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

  // Simple ActionCable job completion listener
  const setupJobCompletionListener = () => {
    try {
      dataSyncManager.subscribe(userId);
      
      // Listen for analytics job completion
      const handleJobCompletion = (data) => {
        console.log('[ViewsChart] 🔔 Job completed:', data);
        
        if (data.job_type === 'fetch_youtube_analytics' && data.status === 'success') {
          console.log('[ViewsChart] ✅ Analytics job completed - refreshing chart data...');
          refreshChartData();
        }
      };
      
      // Listen for analytics-specific job completion
      const handleAnalyticsCompletion = (data) => {
        console.log('[ViewsChart] 📊 Analytics job completed:', data);
        if (data.status === 'success') {
          console.log('[ViewsChart] ✅ Refreshing chart data...');
          refreshChartData();
        }
      };
      
      dataSyncManager.onDataStatus('job_completed', handleJobCompletion);
      dataSyncManager.onDataStatus('analytics_job_completed', handleAnalyticsCompletion);
      
    } catch (error) {
      console.error('[ViewsChart] ActionCable setup failed:', error);
    }
  };

  // Simple refresh function for when jobs complete
  const refreshChartData = async () => {
    try {
      setIsUpdating(true);
      console.log('[ViewsChart] 🔄 Refreshing chart data after job completion...');
      
      const response = await fetch('/api/v1/analytics?period=last_28', {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.getAttribute('content')
        }
      });
      
      if (response.ok) {
        const data = await response.json();
        console.log('[ViewsChart] ✅ Fresh data received:', data.chart_data?.length || 0, 'points');
        
        if (data.success && data.chart_data && Array.isArray(data.chart_data)) {
          // SMART: Validate data quality before updating
          const hasRealViews = data.chart_data.some(point => (point.views || 0) > 0);
          const totalViews = data.chart_data.reduce((sum, point) => sum + (point.views || 0), 0);
          
          console.log('[ViewsChart] 📊 Fresh data analysis:', {
            points: data.chart_data.length,
            hasRealViews,
            totalViews,
            sample: data.chart_data.slice(0, 3).map(p => ({ date: p.date, views: p.views }))
          });
          
          if (hasRealViews && totalViews > 0) {
            console.log('[ViewsChart] 📊 Updating chart with REAL fresh data...');
          setMetrics(data.chart_data);
          setError(null);
          
          // Clear initial loading state if this was an initial sync
          if (isInitialLoading) {
              console.log('[ViewsChart] 🎉 Initial sync completed with real data - clearing loading state');
            setIsInitialLoading(false);
            }
          } else {
            console.log('[ViewsChart] ⚠️ Fresh data has 0 views - keeping loading state for reconnect scenario');
            // Don't update the chart or clear loading state if data is still zeros
          }
        } else {
          console.warn('[ViewsChart] ⚠️ Invalid response format, keeping current data');
        }
      } else {
        console.warn('[ViewsChart] ⚠️ API request failed, keeping current data');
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
    
    // Only render chart if we have data
    if (metrics.length === 0) {
      console.log('ViewsChart: No metrics available, showing empty state');
      return;
    }
    
    console.log('ViewsChart: Proceeding with chart render - metrics:', metrics.length);
    console.log('ViewsChart received multiChannelData:', multiChannelData);
    console.log('ViewsChart received singleChannelColor:', singleChannelColor);
    
    // Check if we have multi-channel data
    const isMultiChannel = multiChannelData && multiChannelData.channels && Object.keys(multiChannelData.channels).length > 0;
    console.log('🎨 Multi-channel mode:', isMultiChannel);
    
    // Check if we have single-channel color preservation
    const hasSingleChannelColor = singleChannelColor && singleChannelColor.primary;
    console.log('🎨 Single-channel color mode:', hasSingleChannelColor, singleChannelColor?.name);
    
    // Handle both array and object data formats
    let chartMetrics = [];
    if (Array.isArray(metrics)) {
      chartMetrics = metrics;
    } else if (metrics && typeof metrics === 'object') {
      // Convert object to array if needed
      chartMetrics = Object.values(metrics);
    }

    console.log('📊 Processed chartMetrics:', chartMetrics);

    // 🧪 Debug raw metrics and fallback shaping
    if (Array.isArray(metrics) && metrics.length > 0) {
      console.log("🧪 Sample raw metric:", metrics[0]);
      console.log("📊 Chart preview:", metrics.slice(0, 3).map(m => ({
        date: m.analytics_date || m.date || m.day,
        views: m.views || m.total_views || m.daily_views,
        raw: m
      })));
    }

    // Only try to fix metrics if we have data to work with
    let chartMetricsFixed = [];
    if (Array.isArray(metrics) && metrics.length > 0) {
      chartMetricsFixed = metrics.map(m => ({
        date: m.analytics_date || m.date || m.day,
        views: m.views ?? m.total_views ?? m.daily_views ?? 0,
        estimated: m.estimated || m.is_estimated, // 🎯 PRESERVE ESTIMATED FLAG!
      })).filter(m => m.date && m.views !== undefined);
      
      console.log("✅ Fixed chart metrics:", chartMetricsFixed.length, "items");
      console.log("🎯 Fixed metrics with estimated flags:", chartMetricsFixed.slice(-5));
    }

    // Use the better of the two metric arrays
    if (chartMetricsFixed.length > 0) {
      console.log("✅ Using fixed metrics");
      chartMetrics = chartMetricsFixed;
    }

    console.log('📊 Final metrics for chart:', chartMetrics.length, 'items');

    // Only show empty state if we truly have no usable data
    if (!chartMetrics || chartMetrics.length === 0) {
      console.log('📊 Chart: No usable data');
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

        // Check if we have multi-channel data
        if (isMultiChannel && multiChannelData?.channels) {
          console.log('🎨 Building multi-channel datasets...');
          
          // Create datasets for each channel
          Object.entries(multiChannelData.channels).forEach(([channelName, channelInfo]) => {
            const channelData = channelInfo.data || [];
            const channelColors = channelInfo.colors || {
              primary: '#6b7280',
              light: '#9ca3af',
              estimated: '#d1d5db'
            };
            
            console.log(`🎨 Processing channel: ${channelName}`, {
              dataLength: channelData.length,
              colors: channelColors
            });
            
            // Split channel data into official and estimated
            const officialData = [];
            const estimatedData = [];
            let lastOfficialIndex = -1;
            let lastOfficialValue = null;
            
            // First pass: build official data and find the last official point
            channelData.forEach((m, index) => {
              const views = m.views ?? 0;
              if (m.estimated === true) {
                officialData.push({ x: index, y: null });
              } else {
                officialData.push({ x: index, y: views });
                lastOfficialIndex = index;
                lastOfficialValue = views;
              }
            });
            
            // Second pass: build estimated data starting from last official point
            channelData.forEach((m, index) => {
              const views = m.views ?? 0;
              if (m.estimated === true) {
                estimatedData.push({ x: index, y: views });
              } else if (index === lastOfficialIndex) {
                estimatedData.push({ x: index, y: views });
              } else {
                estimatedData.push({ x: index, y: null });
              }
            });
            
            // Add official data dataset for this channel
            if (officialData.some(d => d.y !== null)) {
              datasets.push({
                label: `${channelName} (Official)`,
                data: officialData,
                borderColor: channelColors.primary,
                backgroundColor: channelColors.primary + '20',
                fill: false,
                tension: 0.1,
                pointRadius: 0,
                pointHoverRadius: 8,
                spanGaps: false,
                borderWidth: 2
              });
            }
            
            // Add estimated data dataset for this channel (dashed)
            if (estimatedData.some(d => d.y !== null)) {
              datasets.push({
                label: `${channelName} (Estimated)`,
                data: estimatedData,
                borderColor: channelColors.estimated,
                backgroundColor: 'transparent',
                borderDash: [8, 4],
                fill: false,
                tension: 0.1,
                pointRadius: 0,
                pointHoverRadius: 8,
                spanGaps: false,
                borderWidth: 2
              });
            }
          });
          
          console.log(`🎨 Created ${datasets.length} datasets for ${Object.keys(multiChannelData.channels).length} channels`);
          
        } else {
          console.log('🎨 Building single-channel datasets...');
          
          // Original single-channel logic with estimated data support
          const officialData = [];
          const estimatedData = [];
          let lastOfficialIndex = -1;
          let lastOfficialValue = null;
          
          // Debug: Check for estimated data in the dataset  
          const estimatedCount = chartMetrics.filter(m => m.estimated === true || m.estimated === 'true' || m.is_estimated === true).length;
          console.log('🔍 Debugging estimated data:');
          console.log('🔍 Total metrics:', chartMetrics.length);
          console.log('🔍 Estimated count:', estimatedCount);
          console.log('🔍 Sample metrics with estimated flags:', chartMetrics.slice(-5).map(m => ({
            date: m.date || m.analytics_date,
            views: m.views || m.total_views,
            estimated: m.estimated,
            is_estimated: m.is_estimated
          })));
          
          // 🎯 KEY DEBUG: Show if we have real estimated data from API
          if (estimatedCount > 0) {
            console.log('🎯 FOUND REAL ESTIMATED DATA FROM API!', estimatedCount, 'estimated points');
          } else {
            console.log('🎯 No estimated data from API - will try fallback generation');
          }

          // Build datasets with visual connection but clean tooltips
          chartMetrics.forEach((m, index) => {
            const views = m.views ?? m.total_views ?? 0;
            const isEstimated = m.estimated === true || m.estimated === 'true' || m.is_estimated === true;
            
            console.log(`🎯 Point ${index}: views=${views}, estimated=${isEstimated}, date=${m.date || m.analytics_date}`);
            
            if (isEstimated) {
              officialData.push({ x: index, y: null });
              estimatedData.push({ x: index, y: views, isOriginalEstimated: true });
            } else {
              officialData.push({ x: index, y: views, isOriginalEstimated: false });
              estimatedData.push({ x: index, y: null });
              lastOfficialIndex = index;
              lastOfficialValue = views;
            }
          });
          
          // Add connection point to estimated dataset for visual continuity
          if (lastOfficialIndex >= 0 && lastOfficialValue !== null) {
            estimatedData[lastOfficialIndex] = { 
              x: lastOfficialIndex, 
              y: lastOfficialValue, 
              isOriginalEstimated: false
            };
            console.log('🎯 Added connection point at index', lastOfficialIndex, 'for visual continuity');
          }

          // Official data line
          if (officialData.some(d => d.y !== null)) {
            console.log('✅ Adding official dataset');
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

          // Estimated data line (dashed)
          if (estimatedData.some(d => d.y !== null)) {
            console.log('🎯 ✅ ADDING ORANGE ESTIMATED DATASET!');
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
                position: 'bottom'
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

      // Full loading overlay for initial sync
      isInitialLoading && h('div', { style: overlayStyle, key: 'initial-loading' }, [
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

      // Error overlay (only for critical errors)
      error && h('div', { style: { ...overlayStyle, backgroundColor: 'rgba(248, 250, 252, 0.95)' }, key: 'chart-error' }, [
        h('div', { style: { textAlign: 'center' } }, [
          h('div', { style: { fontSize: '2rem', marginBottom: '8px' } }, '⚠️'),
          h('p', { style: { margin: 0, color: '#6b7280' } }, `Chart error: ${error}`)
        ])
      ]),

      // Simple update indicator (only when refreshing data)
      isUpdating && h('div', { 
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
          zIndex: 2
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
        h('span', {}, 'Updating...')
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