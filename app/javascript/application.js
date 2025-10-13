console.log("--- [START] app/javascript/application.js ---");
// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"

// First-paint probe (diagnostics only). Safe to keep; produces console logs.
import "utils/first_paint_probe"

// CRITICAL: Apply theme BEFORE any other imports to prevent FOUC
import { applyThemeEarly } from "controllers/theme_controller"
applyThemeEarly();

import "controllers"
import "channels"

import "utils/global_loader"
import Rails from "@rails/ujs";
Rails.start();

if (new URLSearchParams(window.location.search).get('debug') === 'true') {
  window.DEBUG_VIEWS = true;
  console.info('[CreatorHub DEBUG] Debug mode enabled via ?debug=true');
}

window.triggerYoutubeRefresh = function(btn) {
  if (!btn) return;
  
  // Prevent double-clicks
  if (btn.disabled) return;
  
  const spinner = document.getElementById('yt-refresh-spinner');
  const icon = btn.querySelector('i.fas.fa-sync-alt');
  
  btn.disabled = true;
  if (spinner) spinner.classList.remove('d-none');
  if (icon) icon.classList.add('fa-spin');
  
  fetch('/api/v1/youtube_daily_metrics/refresh', {
    method: 'POST',
    headers: { 'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content }
  })
    .then(r => {
      if (!r.ok) return r.json().then(j => { throw j; });
      return r.json();
    })
    .then((data) => {
      if (data.success && data.job_id) {
        // Start polling for job status
        pollJobStatus(data.job_id, btn, spinner, icon);
      } else {
        const message = data.message || 'YouTube analytics refresh triggered!';
        if (window.showToast) window.showToast(message, 'success');
        resetButton(btn, spinner, icon);
      }
    })
    .catch(e => {
      if (e && e.error && e.error.includes('maximum number of refreshes')) {
        if (window.showToast) window.showToast('You have reached the maximum number of refreshes for today. Please try again tomorrow.', 'warn');
      } else {
        if (window.showToast) window.showToast('There was an issue refreshing analytics.', 'warn');
      }
      resetButton(btn, spinner, icon);
    });
}

// Legacy pollJobStatus function removed - polling now handled by metrics_loader_controller.js
function pollJobStatus(jobId, btn, spinner, icon) {
  console.log('🚫 Legacy polling disabled - using metrics_loader_controller.js instead');
  resetButton(btn, spinner, icon);
  if (window.showToast) {
    window.showToast('Refresh system updated - please reload the page', 'info');
  }
}

function resetButton(btn, spinner, icon) {
  btn.disabled = false;
  if (spinner) spinner.classList.add('d-none');
  if (icon) icon.classList.remove('fa-spin');
}

// Videos refresh functionality
window.triggerVideosRefresh = function(btn) {
  if (!btn) return;
  
  // Prevent double-clicks
  if (btn.disabled) return;
  
  const spinner = document.getElementById('videos-refresh-spinner');
  const icon = btn.querySelector('i.fas.fa-sync-alt');
  
  btn.disabled = true;
  if (spinner) spinner.classList.remove('d-none');
  if (icon) icon.classList.add('fa-spin');
  
  fetch('/videos/refresh', {
    method: 'POST',
    headers: { 
      'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content,
      'Content-Type': 'application/json'
    }
  })
    .then(r => {
      if (!r.ok) return r.json().then(j => { throw j; });
      return r.json();
    })
    .then((data) => {
      if (data.success) {
        const message = data.message || 'Videos refresh started!';
        if (window.showToast) window.showToast(message, 'success');
        
        // Auto-refresh the page after a delay to show new videos
        setTimeout(() => {
          if (window.showToast) window.showToast('Refreshing page to show new videos...', 'info');
          window.location.reload();
        }, 5000); // 5 seconds delay
        
        resetVideosButton(btn, spinner, icon);
      } else {
        if (window.showToast) window.showToast(data.error || 'Failed to refresh videos', 'error');
        resetVideosButton(btn, spinner, icon);
      }
    })
    .catch(e => {
      console.error('Videos refresh error:', e);
      const errorMessage = e && e.error ? e.error : 'Failed to refresh videos. Please try again.';
      if (window.showToast) window.showToast(errorMessage, 'error');
      resetVideosButton(btn, spinner, icon);
    });
}

function resetVideosButton(btn, spinner, icon) {
  btn.disabled = false;
  if (spinner) spinner.classList.add('d-none');
  if (icon) icon.classList.remove('fa-spin');
}

console.log("--- [END] app/javascript/application.js ---");
