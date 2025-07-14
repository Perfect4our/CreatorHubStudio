import React, { useState, useEffect, useRef } from 'react';
import "chart.js/auto";
import * as jspdf from 'jspdf';
import * as html2canvas from 'html2canvas';


// Note: This component is written in plain JS with React.createElement
// because the current importmap setup does not support JSX compilation.

export default function ViewsChart({ metrics, summary, theme }) {
    const canvasRef = useRef(null);
    const chartRef = useRef(null);
    const h = React.createElement;

    useEffect(() => {
        if (!canvasRef.current || !metrics || metrics.length === 0) return;
        const buildChart = async () => {
          const ChartLib = (await import("chart.js/auto")).default;

          const colors = {
            text: theme === 'dark' ? '#e5e7eb' : '#374151',
            grid: theme === 'dark' ? 'rgba(156,163,175,0.2)' : 'rgba(209,213,219,0.4)', // subtle grid
            primaryBorder: theme === 'dark' ? '#4ade80' : '#2563eb',
            primaryFillStart: theme === 'dark' ? 'rgba(74,222,128,0.4)' : 'rgba(37,99,235,0.3)',
            primaryFillEnd: theme === 'dark' ? 'rgba(74,222,128,0.0)' : 'rgba(37,99,235,0.0)',
            tooltipBg: theme === 'dark' ? '#1f2937' : '#ffffff',
            spikeUp: 'rgba(34, 197, 94, 0.9)',
            spikeDown: 'rgba(239, 68, 68, 0.9)',
          };

          const ctx = canvasRef.current.getContext("2d");
          // Build gradient for area fill
          const gradient = ctx.createLinearGradient(0, 0, 0, canvasRef.current.height);
          gradient.addColorStop(0, colors.primaryFillStart);
          gradient.addColorStop(1, colors.primaryFillEnd);

          if (chartRef.current) chartRef.current.destroy();

          const labels = metrics.map(m => new Date(m.date).toLocaleDateString(undefined, { month: "short", day: "numeric" }));
          const viewsData = metrics.map(m => m.views);

          const datasets = [{
            label: "Views",
            data: viewsData,
            borderColor: colors.primaryBorder,
            backgroundColor: gradient,
            fill: true,
            tension: 0.4,
            cubicInterpolationMode: 'monotone',
            pointRadius: 4,
            pointHoverRadius: 6,
          }];

          if (summary.can_view_spikes && summary.spikes?.length) {
            datasets.push({
              type: "scatter",
              label: "Spikes",
              data: summary.spikes.map(spike => {
                const idx = metrics.findIndex(m => m.date === spike.date);
                return idx !== -1 ? { x: idx, y: metrics[idx].views, _custom: spike } : null;
              }).filter(Boolean),
              pointBackgroundColor: (ctx) => (ctx.raw?._custom.type === 'up' ? colors.spikeUp : colors.spikeDown),
              pointRadius: 6,
              pointHoverRadius: 8,
            });
          }

          chartRef.current = new ChartLib(ctx, {
            type: "line",
            data: { labels, datasets },
            options: {
              responsive: true,
              maintainAspectRatio: false,
              plugins: {
                legend: { display: false },
                tooltip: {
                  enabled: true,
                  backgroundColor: colors.tooltipBg,
                  titleColor: colors.text,
                  bodyColor: colors.text,
                  borderColor: colors.grid,
                  borderWidth: 1,
                  callbacks: {
                    title: (c) => {
                        // For spikes, show a custom title
                        if (c[0].dataset.label === 'Spikes') return c[0].raw._custom.type === 'up' ? '📈 View Spike' : '📉 View Drop';
                        return '';
                    },
                    label: (c) => {
                      if (c.dataset.label === 'Spikes') return `Spike: ${c.raw._custom.message}`;
                      const fullDate = new Date(metrics[c.dataIndex].date).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
                      return `${fullDate}: ${c.formattedValue} views`;
                    },
                    afterLabel: (c) => c.dataset.label === 'Spikes' ? c.raw._custom.insight : null
                  },
                },
              },
              scales: {
                y: {
                  beginAtZero: true,
                  ticks: { color: colors.text, callback: (v) => (v >= 1e6 ? `${v/1e6}M` : v >= 1e3 ? `${v/1e3}K` : v) },
                  grid: { color: colors.grid, borderWidth: 0 },
                },
                x: { ticks: { color: colors.text }, grid: { display: false }, title: { display: false } },
              },
            },
          });
        };
        buildChart();
        return () => chartRef.current?.destroy();
    }, [metrics, theme]);

    const openAIHelp = () => {
        const btn = document.getElementById('chat-button');
        if (btn) btn.click();
    };

    const formatTrend = (change) => {
        if (change === null || change === undefined) return h('span', { className: 'text-gray-500' }, '–');
        const color = change > 0 ? 'text-green-500' : 'text-red-500';
        const arrow = change > 0 ? '▲' : '▼';
        return h('span', { className: color }, `${arrow} ${Math.abs(change)}%`);
    };
    
    // --- RENDER LOGIC ---
    const { views, watch_time, subscribers, revenue } = summary || {};

    let kpiMessage = 'Your views are holding steady. Keep it up!';
    let kpiColor = 'text-gray-600 dark:text-gray-300';

    if (views && views.change > 3) {
        kpiMessage = `Nice! Your views are up ${views.change}% from last period.`;
        kpiColor = 'text-green-600 dark:text-green-400';
    } else if (views && views.change < -3) {
        kpiMessage = `Your views dropped ${Math.abs(views.change)}% compared to last period. Open the AI strategist for help.`;
        kpiColor = 'text-red-600 dark:text-red-400';
    }

    return h('div', { className: 'relative h-72 md:h-80' },
        h('canvas', { ref: canvasRef })
    );
} 