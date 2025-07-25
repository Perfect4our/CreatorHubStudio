import React from 'react';

// Simple component to show when no chart data is available
export default function EmptyChartMessage({ message = 'No chart data available yet.' }) {
  const h = React.createElement;

  return h('div', {
    style: {
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      height: '300px',
      backgroundColor: '#f9fafb',
      borderRadius: '8px',
      border: '2px dashed #d1d5db'
    }
  }, [
    h('div', {
      key: 'content',
      style: { textAlign: 'center' }
    }, [
      h('div', {
        key: 'icon',
        style: { fontSize: '2rem', marginBottom: '8px', color: '#9ca3af' }
      }, '📊'),
      h('p', {
        key: 'message',
        style: { color: '#6b7280', fontSize: '14px', margin: 0 }
      }, message),
      h('p', {
        key: 'subtitle',
        style: { color: '#9ca3af', fontSize: '12px', marginTop: '4px', margin: 0 }
      }, 'Data will appear here once available')
    ])
  ]);
} 