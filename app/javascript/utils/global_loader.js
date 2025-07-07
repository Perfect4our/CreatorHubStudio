// Global Loading Overlay Utility
// Provides showGlobalLoader / hideGlobalLoader functions and patches fetch + Turbo

const LOADER_ID = 'global-loading-overlay';
let activeRequests = 0;

function ensureOverlay() {
  if (document.getElementById(LOADER_ID)) return;

  const overlay = document.createElement('div');
  overlay.id = LOADER_ID;
  overlay.className = [
    'fixed', 'inset-0', 'h-[100dvh]', 'bg-black/40', 'backdrop-blur-sm',
    'flex', 'items-center', 'justify-center', 'opacity-0', 'pointer-events-none',
    'transition-opacity', 'duration-200', 'z-[1000]'
  ].join(' ');

  const spinner = document.createElement('div');
  spinner.className = 'animate-spin h-12 w-12 border-4 border-t-transparent border-white rounded-full';
  overlay.appendChild(spinner);

  document.body.appendChild(overlay);
}

function showOverlay() {
  const el = document.getElementById(LOADER_ID);
  if (el) {
    el.classList.remove('opacity-0', 'pointer-events-none');
    el.classList.add('opacity-100');
  }
}

function hideOverlay() {
  const el = document.getElementById(LOADER_ID);
  if (el) {
    el.classList.add('opacity-0');
    setTimeout(() => {
      el.classList.add('pointer-events-none');
    }, 200);
  }
}

export function showGlobalLoader() {
  activeRequests++;
  if (activeRequests === 1) showOverlay();
}

export function hideGlobalLoader() {
  activeRequests = Math.max(activeRequests - 1, 0);
  if (activeRequests === 0) hideOverlay();
}

function patchFetch() {
  const original = window.fetch;
  window.fetch = (...args) => {
    let timer = setTimeout(showGlobalLoader, 150);
    return original(...args).finally(() => {
      clearTimeout(timer);
      hideGlobalLoader();
    });
  };
}

function patchTurbo() {
  document.addEventListener('turbo:visit', () => showGlobalLoader());
  document.addEventListener('turbo:load', () => hideGlobalLoader());
}

function init() {
  ensureOverlay();
  patchFetch();
  patchTurbo();
  window.showGlobalLoader = showGlobalLoader;
  window.hideGlobalLoader = hideGlobalLoader;
}

document.addEventListener('DOMContentLoaded', init); 