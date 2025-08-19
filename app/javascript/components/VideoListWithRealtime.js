import React, { useEffect, useState } from 'react';
import dataSyncManager from "channels/data_sync_channel";

// Real-time Video List Component with ActionCable integration
export default function VideoListWithRealtime({ 
  initialVideos, 
  theme,
  userId
}) {
  const [isLoading, setIsLoading] = useState(true);
  const [hasData, setHasData] = useState(false);
  
  // Safe initialization of videos with error handling
  const [videos, setVideos] = useState(() => {
    try {
      // Handle case where initialVideos might be a string or malformed
      if (typeof initialVideos === 'string') {
        console.warn('[VideoList] initialVideos is string, parsing...', initialVideos);
        return JSON.parse(initialVideos);
      }
      return Array.isArray(initialVideos) ? initialVideos : [];
    } catch (e) {
      console.error('[VideoList] Error parsing initialVideos:', e, initialVideos);
      return [];
    }
  });
  
  const [error, setError] = useState(null);
  const h = React.createElement;

  // Helper to determine current theme
  const currentTheme = theme || (document.documentElement.getAttribute('data-theme') || 'light');

  // Setup ActionCable subscription for real-time updates
  useEffect(() => {
    if (!userId) return;

    console.log('[VideoList] Setting up real-time data sync for user:', userId);
    
    // Subscribe to data sync manager
    dataSyncManager.subscribe(userId);

    // Register callback for videos data status updates
    const handleVideosDataStatus = (data) => {
      console.log('[VideoList] Received videos data status:', data);
      
      if (data.ready) {
        console.log('[VideoList] Videos data is ready, fetching updated data...');
        fetchUpdatedVideosData();
      } else {
        console.log('[VideoList] Videos data not ready yet, staying in loading state');
      }
    };

    dataSyncManager.onDataStatus('videos_data_status', handleVideosDataStatus);

    // Start periodic checks for data readiness (use same interval as views chart)
    dataSyncManager.startPeriodicChecks(3000);

    // Initial status check
    setTimeout(() => {
      dataSyncManager.checkVideosData();
    }, 1500); // Offset slightly from views chart

    // Cleanup on unmount
    return () => {
      dataSyncManager.offDataStatus('videos_data_status', handleVideosDataStatus);
    };
  }, [userId]);

  // Fetch updated videos data from API
  const fetchUpdatedVideosData = async () => {
    try {
      console.log('[VideoList] Fetching updated videos data...');
      
      const response = await fetch('/api/v1/videos');
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }
      
      const data = await response.json();
      console.log('[VideoList] Received updated data:', data);
      
      if (data && data.length > 0) {
        setVideos(data);
        setHasData(true);
        setIsLoading(false);
        setError(null);
        console.log('[VideoList] Successfully updated with real data');
      } else {
        console.log('[VideoList] No data in response, continuing to wait...');
      }
    } catch (err) {
      console.error('[VideoList] Error fetching updated data:', err);
      setError(err.message);
    }
  };

  // Check initial data state
  useEffect(() => {
    if (initialVideos && initialVideos.length > 0) {
      console.log('[VideoList] Has initial data, not showing skeleton');
      setVideos(initialVideos);
      setHasData(true);
      setIsLoading(false);
    } else {
      console.log('[VideoList] No initial data, showing skeleton loader');
      setIsLoading(true);
      setHasData(false);
    }
  }, [initialVideos]);

  // Format view count
  const formatViews = (views) => {
    if (!views) return '0';
    if (views >= 1000000) {
      return (views / 1000000).toFixed(1) + 'M';
    } else if (views >= 1000) {
      return (views / 1000).toFixed(1) + 'K';
    }
    return views.toLocaleString();
  };

  // Format date
  const formatDate = (dateString) => {
    const date = new Date(dateString);
    return date.toLocaleDateString('en-US', { 
      month: 'short', 
      day: 'numeric',
      year: 'numeric'
    });
  };

  // Render skeleton loader while loading
  if (isLoading || !hasData) {
    return h('div', {
      className: 'skeleton-container videos-list-skeleton',
      'data-theme': currentTheme
    }, [
      h('div', { className: 'skeleton-spinner', key: 'spinner' }),
      h('div', { 
        className: 'skeleton-text', 
        key: 'text' 
      }, 'Loading videos...')
    ]);
  }

  // Render error state
  if (error) {
    return h('div', {
      className: 'skeleton-container videos-list-skeleton',
      'data-theme': currentTheme,
      style: { 
        flexDirection: 'column', 
        color: currentTheme === 'dark' ? '#ef4444' : '#dc2626' 
      }
    }, [
      h('div', { key: 'error-icon' }, '⚠️'),
      h('div', { key: 'error-text', style: { marginTop: '8px' } }, `Error loading videos: ${error}`)
    ]);
  }

  // Render video list
  return h('div', {
    className: 'videos-container',
    style: {
      background: currentTheme === 'dark' ? '#1a202c' : '#ffffff',
      borderRadius: '12px',
      border: `1px solid ${currentTheme === 'dark' ? '#2d3748' : '#e2e8f0'}`,
      overflow: 'hidden'
    }
  }, [
    // No header needed - parent component handles title

    // Videos list
    h('div', {
      key: 'videos-list',
      style: {
        maxHeight: '400px',
        overflowY: 'auto'
      }
    }, videos.slice(0, 10).map((video, index) => 
      h('div', {
        key: video.id || index,
        style: {
          display: 'flex',
          padding: '12px 20px',
          borderBottom: index < 9 ? `1px solid ${currentTheme === 'dark' ? '#2d3748' : '#e2e8f0'}` : 'none',
          transition: 'background-color 0.2s',
          cursor: 'pointer'
        },
        onMouseEnter: (e) => {
          e.target.style.backgroundColor = currentTheme === 'dark' ? '#2d3748' : '#f8fafc';
        },
        onMouseLeave: (e) => {
          e.target.style.backgroundColor = 'transparent';
        }
      }, [
        // Thumbnail
        h('div', {
          key: 'thumbnail',
          style: {
            width: '80px',
            height: '45px',
            backgroundColor: currentTheme === 'dark' ? '#374151' : '#e5e7eb',
            borderRadius: '4px',
            marginRight: '12px',
            backgroundImage: video.thumbnail_url ? `url(${video.thumbnail_url})` : 'none',
            backgroundSize: 'cover',
            backgroundPosition: 'center',
            flexShrink: 0
          }
        }),

        // Video info
        h('div', {
          key: 'info',
          style: {
            flex: 1,
            minWidth: 0
          }
        }, [
          // Title
          h('div', {
            key: 'title',
            style: {
              fontSize: '14px',
              fontWeight: '500',
              color: currentTheme === 'dark' ? '#e5e7eb' : '#1f2937',
              marginBottom: '4px',
              overflow: 'hidden',
              textOverflow: 'ellipsis',
              whiteSpace: 'nowrap'
            }
          }, video.title || 'Untitled Video'),

          // Stats
          h('div', {
            key: 'stats',
            style: {
              display: 'flex',
              alignItems: 'center',
              gap: '12px',
              fontSize: '12px',
              color: currentTheme === 'dark' ? '#9ca3af' : '#6b7280'
            }
          }, [
            h('span', { key: 'views' }, `${formatViews(video.view_count)} views`),
            h('span', { key: 'dot' }, '•'),
            h('span', { key: 'date' }, formatDate(video.published_at || video.created_at))
          ])
        ]),

        // View count badge
        h('div', {
          key: 'badge',
          style: {
            padding: '4px 8px',
            backgroundColor: currentTheme === 'dark' ? '#374151' : '#f3f4f6',
            color: currentTheme === 'dark' ? '#9ca3af' : '#6b7280',
            borderRadius: '12px',
            fontSize: '12px',
            fontWeight: '500',
            alignSelf: 'center',
            flexShrink: 0
          }
        }, formatViews(video.view_count))
      ])
    ))
  ]);
}
