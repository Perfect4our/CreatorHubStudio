import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import "chart.js/auto";
import EmptyChartMessage from "components/EmptyChartMessage";

// Note: This component is written in plain JS with React.createElement
// because the current importmap setup does not support JSX compilation.

export default function ViewsChart({ metrics, summary, theme, multiChannelData, singleChannelColor }) {
    const canvasRef = useRef(null);
    const chartRef = useRef(null);
    const [isLoading, setIsLoading] = useState(true);
    const [error, setError] = useState(null);
    const [isMounted, setIsMounted] = useState(false);
    const h = React.createElement;

    useLayoutEffect(() => {
        setIsMounted(true);
        console.log('ViewsChart received metrics:', metrics);
        console.log('ViewsChart received summary:', summary);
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
            console.log('📊 Chart: No usable data - showing empty state');
            setIsLoading(false);
            setError(null);
            return;
        }

        let isMounted = true;

        // Add a small delay to ensure the canvas ref is available
        const initChart = () => {
            if (!canvasRef.current) {
                console.warn('Canvas ref not available, retrying...');
                // Retry after a short delay
                setTimeout(() => {
                    if (isMounted && canvasRef.current) {
                        buildChart();
                    } else if (isMounted) {
                        console.error('Canvas ref still not available after retry');
                        setError('Chart initialization failed');
                        setIsLoading(false);
                    }
                }, 100);
                return;
            }
            buildChart();
        };

        const buildChart = async () => {
            try {
                setIsLoading(true);
                setError(null);

                const ChartLib = (await import("chart.js/auto")).default;

                if (!isMounted || !canvasRef.current) return; // Component unmounted or ref missing

                // Use single-channel color if provided, otherwise use homepage theme colors
                console.log('🎨 ViewsChart theme received:', theme);
                console.log('🎨 Single channel color:', singleChannelColor);
                const baseColor = singleChannelColor ? singleChannelColor.primary : (theme === 'dark' ? '#0ea5e9' : '#2563eb');
                const estimatedColor = singleChannelColor ? singleChannelColor.estimated : (theme === 'dark' ? '#22c55e' : '#ea580c'); // Homepage green for dark mode
                console.log('🎨 Colors selected:', { baseColor, estimatedColor, theme });
                
                // Convert hex to rgba for gradients
                const hexToRgba = (hex, opacity) => {
                    const r = parseInt(hex.slice(1, 3), 16);
                    const g = parseInt(hex.slice(3, 5), 16);
                    const b = parseInt(hex.slice(5, 7), 16);
                    return `rgba(${r}, ${g}, ${b}, ${opacity})`;
                };

                const colors = {
                    text: theme === 'dark' ? '#ffffff' : '#374151',
                    grid: theme === 'dark' ? 'rgba(255,255,255,0.2)' : 'rgba(209,213,219,0.4)',
                    primaryBorder: baseColor,
                    primaryFillStart: hexToRgba(baseColor, 0.3),
                    primaryFillEnd: hexToRgba(baseColor, 0.0),
                    estimatedBorder: estimatedColor,
                    tooltipBg: theme === 'dark' ? '#1f2937' : '#ffffff',
                    spikeUp: 'rgba(34, 197, 94, 0.9)',
                    spikeDown: 'rgba(239, 68, 68, 0.9)',
                };

                const ctx = canvasRef.current.getContext("2d");
                if (!ctx) {
                    console.error('Failed to get canvas context');
                    setError('Failed to initialize chart context');
                    setIsLoading(false);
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
                        // Parse the date directly without timezone conversion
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
                                // Include the last official point in estimated data to connect the lines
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
                                backgroundColor: channelColors.primary + '20', // Add transparency
                                fill: false,
                                tension: 0.1, // Reduced for straighter lines
                                pointRadius: 0, // Remove dots
                                pointHoverRadius: 8, // Show on hover only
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
                                tension: 0.1, // Reduced for straighter lines
                                pointRadius: 0, // Remove dots
                                pointHoverRadius: 8, // Show on hover only
                                spanGaps: false,
                                borderWidth: 2
                            });
                        }
                    });
                    
                    console.log(`🎨 Created ${datasets.length} datasets for ${Object.keys(multiChannelData.channels).length} channels`);
                    
                } else {
                    console.log('🎨 Building single-channel datasets...');
                    console.log('📊 chartMetrics for single-channel:', chartMetrics);
                    console.log('📊 chartMetrics length:', chartMetrics.length);
                    console.log('📊 chartMetrics sample:', chartMetrics[0]);
                    
                    // Original single-channel logic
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
                            // This point is estimated - only add to estimated dataset
                            officialData.push({ x: index, y: null });
                            estimatedData.push({ x: index, y: views, isOriginalEstimated: true });
                        } else {
                            // This point is official - add to official dataset
                            officialData.push({ x: index, y: views, isOriginalEstimated: false });
                            estimatedData.push({ x: index, y: null });
                            lastOfficialIndex = index;
                            lastOfficialValue = views;
                        }
                    });
                    
                    // Add connection point to estimated dataset for visual continuity
                    if (lastOfficialIndex >= 0 && lastOfficialValue !== null) {
                        // Include the last official point in estimated data to connect the lines
                        estimatedData[lastOfficialIndex] = { 
                            x: lastOfficialIndex, 
                            y: lastOfficialValue, 
                            isOriginalEstimated: false  // Mark as connection point, not actually estimated
                        };
                        console.log('🎯 Added connection point at index', lastOfficialIndex, 'for visual continuity');
                    }

                    // Official data line
                    console.log('📊 Official data check:', officialData.some(d => d.y !== null));
                    console.log('📊 Official data sample:', officialData.slice(0, 3));
                    if (officialData.some(d => d.y !== null)) {
                        console.log('✅ Adding official dataset');
                        datasets.push({
                            label: "Official Views",
                            data: officialData,
                            borderColor: colors.primaryBorder,
                            backgroundColor: gradient,
                            fill: true,
                            tension: 0.1, // Reduced for straighter lines
                            pointRadius: 0, // Remove dots
                            pointHoverRadius: 8, // Show on hover only
                            spanGaps: true // Allow connections across null points
                        });
                    } else {
                        console.log('❌ No official data to display');
                    }

                    // Estimated data line (dashed)
                    console.log('📊 Estimated data check:', estimatedData.some(d => d.y !== null));
                    console.log('📊 Estimated data sample:', estimatedData.slice(0, 3));
                    
                    if (estimatedData.some(d => d.y !== null)) {
                        console.log('🎯 ✅ ADDING ORANGE ESTIMATED DATASET!');
                        console.log('🎯 Estimated data points:', estimatedData.filter(d => d.y !== null).length);
                        console.log('🎯 Estimated color:', colors.estimatedBorder);
                        console.log('🎯 Estimated data structure sample:', estimatedData.filter(d => d.y !== null).slice(0, 3));
                        datasets.push({
                            label: "Estimated Views",
                            data: estimatedData,
                            borderColor: colors.estimatedBorder,
                            backgroundColor: 'transparent',
                            borderDash: [8, 4], // More distinct dashing pattern
                            borderWidth: 2.5, // Slightly thicker line
                            fill: false,
                            tension: 0.1, // Reduced for straighter lines
                            pointRadius: 0, // Remove dots
                            pointHoverRadius: 8, // Show on hover only
                            spanGaps: true // Allow smooth connections
                        });
                    } else {
                        console.log('❌ No estimated data to display');
                    }
                }

                console.log('📊 Final datasets count:', datasets.length);
                console.log('📊 Final datasets:', datasets.map(d => ({ label: d.label, dataLength: d.data.length })));

                // Fallback: single dataset if no estimated/official distinction
                if (datasets.length === 0) {
                    console.warn('❌ No datasets created - using fallback');
                    console.warn('📊 Debug info:', { chartMetrics, isMultiChannel, multiChannelData });
                    const viewsData = chartMetrics.map(m => m.views || m.total_views || 0);
                    datasets.push({
                        label: "Views",
                        data: viewsData,
                        borderColor: colors.primaryBorder,
                        backgroundColor: gradient,
                        fill: true,
                        tension: 0.1, // Reduced for straighter lines
                        pointRadius: 0, // Remove dots
                        pointHoverRadius: 8, // Show on hover only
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

                if (!isMounted || !canvasRef.current) return;

                console.log('Creating chart with datasets:', datasets);
                console.log('Chart labels:', labels);
                
                // Debug: Check for zero values in the data (works for both single and multi-channel)
                const allDataPoints = datasets.reduce((acc, dataset) => {
                    if (dataset.data && Array.isArray(dataset.data)) {
                        return acc.concat(dataset.data.filter(d => d && typeof d === 'object' && d.y !== null));
                    }
                    return acc;
                }, []);
                const zeroPoints = allDataPoints.filter(d => d.y === 0);
                console.log('📊 Total data points:', allDataPoints.length);
                console.log('📊 Zero value points:', zeroPoints.length, zeroPoints);
                console.log('📊 Dataset count:', datasets.length);
                console.log('📊 Multi-channel mode:', isMultiChannel);

                chartRef.current = new ChartLib(ctx, {
                    type: "line",
                    data: { labels, datasets },
                    options: {
                        responsive: true,
                        maintainAspectRatio: false,
                        interaction: {
                            intersect: false, // Show tooltip even when not directly over a point
                            mode: 'index',    // Find closest data point by X axis
                            axis: 'x'         // Only consider X axis for finding closest point
                        },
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
                                position: 'nearest', // Position tooltip near cursor
                                caretPadding: 10,     // Add padding around tooltip
                                displayColors: true,   // Show dataset colors in tooltip
                                filter: function(tooltipItem) {
                                    // Hide estimated dataset tooltip for connection points
                                    if (tooltipItem.dataset.label === 'Estimated Views') {
                                        const dataPoint = tooltipItem.dataset.data[tooltipItem.dataIndex];
                                        console.log('🎯 Tooltip filter check:', {
                                            index: tooltipItem.dataIndex,
                                            dataPoint: dataPoint,
                                            isOriginalEstimated: dataPoint?.isOriginalEstimated
                                        });
                                        // Hide if this is a connection point (not originally estimated)
                                        if (dataPoint && dataPoint.isOriginalEstimated === false) {
                                            console.log('🎯 Hiding estimated tooltip for connection point');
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
                                                // Parse the date directly without timezone conversion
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
                            // Change cursor to pointer when hovering over chart area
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
                                ticks: { color: colors.text }, 
                                grid: { display: false }, 
                                title: { display: false } 
                            },
                        },
                    },
                });

                console.log('Chart created successfully');
                setIsLoading(false);
            } catch (error) {
                console.error("Failed to build chart", error);
                setError(error.message);
                setIsLoading(false);
            }
        };

        // Start initialization after layout to ensure DOM is committed
        initChart();

        return () => {
            isMounted = false;
            if (chartRef.current) {
                chartRef.current.destroy();
                chartRef.current = null;
            }
        };
    }, [metrics, theme, summary]);

    // Render function always includes the canvas container
    const containerStyle = { position: 'relative', height: '300px' };
    const overlayStyle = {
      position: 'absolute', top: 0, left: 0, right: 0, bottom: 0,
      display: 'flex', alignItems: 'center', justifyContent: 'center',
      backgroundColor: 'rgba(255,255,255,0.8)',
      zIndex: 1
    };

    return (
      h('div', { style: containerStyle, key: 'chart-wrapper' }, [
        // Always render the canvas
        h('canvas', { ref: canvasRef, key: 'chart-canvas', style: { width: '100%', height: '100%' } }),

        // Error overlay
        error && h('div', { style: overlayStyle, key: 'chart-error' }, [
          h('div', { style: { textAlign: 'center' } }, [
            h('div', { style: { fontSize: '2rem', marginBottom: '8px' } }, '⚠️'),
            h('p', { style: { margin: 0, color: '#6b7280' } }, `Chart error: ${error}`)
          ])
        ]),

        // Loading overlay with animated skeleton
        isLoading && !error && h('div', { style: { ...overlayStyle, backgroundColor: 'transparent' }, key: 'chart-loading' }, [
          h('div', { 
            style: { 
              width: '100%', 
              height: '100%', 
              display: 'flex', 
              flexDirection: 'column',
              justifyContent: 'center',
              alignItems: 'center',
              position: 'relative'
            } 
          }, [
            // Chart skeleton animation
            h('div', {
              style: {
                width: '90%',
                height: '200px',
                position: 'relative',
                background: theme === 'dark' ? 'linear-gradient(135deg, rgba(30, 41, 59, 0.4) 0%, rgba(51, 65, 85, 0.4) 100%)' : 'linear-gradient(135deg, rgba(248, 250, 252, 0.8) 0%, rgba(241, 245, 249, 0.8) 100%)',
                borderRadius: '12px',
                border: `1px solid ${theme === 'dark' ? 'rgba(71, 85, 105, 0.3)' : 'rgba(203, 213, 225, 0.5)'}`,
                overflow: 'hidden',
                marginBottom: '16px'
              }
            }, [
              // Animated bars skeleton
              ...Array.from({ length: 12 }, (_, i) => 
                h('div', {
                  key: `bar-${i}`,
                  style: {
                    position: 'absolute',
                    bottom: '20px',
                    left: `${8 + i * 7}%`,
                    width: '4px',
                    height: `${30 + Math.sin(i * 0.5) * 40}px`,
                    background: theme === 'dark' 
                      ? 'linear-gradient(to top, rgba(14, 165, 233, 0.6), rgba(14, 165, 233, 0.2))' 
                      : 'linear-gradient(to top, rgba(37, 99, 235, 0.6), rgba(37, 99, 235, 0.2))',
                    borderRadius: '2px',
                    animation: `chart-pulse 2s ease-in-out infinite ${i * 0.1}s`,
                    transformOrigin: 'bottom'
                  }
                })
              ),
              // Grid lines skeleton
              ...Array.from({ length: 4 }, (_, i) => 
                h('div', {
                  key: `grid-${i}`,
                  style: {
                    position: 'absolute',
                    top: `${20 + i * 40}px`,
                    left: '20px',
                    right: '20px',
                    height: '1px',
                    background: theme === 'dark' ? 'rgba(71, 85, 105, 0.3)' : 'rgba(203, 213, 225, 0.4)',
                    opacity: 0.5
                  }
                })
              ),
              // Shimmer effect overlay
              h('div', {
                style: {
                  position: 'absolute',
                  top: 0,
                  left: '-100%',
                  width: '100%',
                  height: '100%',
                  background: theme === 'dark' 
                    ? 'linear-gradient(90deg, transparent, rgba(148, 163, 184, 0.1), transparent)'
                    : 'linear-gradient(90deg, transparent, rgba(255, 255, 255, 0.6), transparent)',
                  animation: 'shimmer 2.5s ease-in-out infinite'
                }
              })
            ]),
            
            // Loading text with spinner
            h('div', { 
              style: { 
                display: 'flex', 
                alignItems: 'center', 
                gap: '8px',
                color: theme === 'dark' ? '#9ca3af' : '#6b7280',
                fontSize: '14px',
                fontWeight: '500'
              } 
            }, [
              h('div', {
                style: {
                  width: '16px',
                  height: '16px',
                  border: `2px solid ${theme === 'dark' ? 'rgba(148, 163, 184, 0.3)' : 'rgba(107, 114, 128, 0.3)'}`,
                  borderTop: `2px solid ${theme === 'dark' ? '#0ea5e9' : '#2563eb'}`,
                  borderRadius: '50%',
                  animation: 'spin 1s linear infinite'
                }
              }),
              h('span', {}, 'Loading chart data...')
            ])
          ])
        ])
      ])
    );

} 