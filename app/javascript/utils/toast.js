// Lightweight toast notification system
// Usage: import { showToast } from '../utils/toast';
// showToast('Hello world', 'success');

const TOAST_CONTAINER_ID = 'toast-container';

function ensureContainer() {
  let el = document.getElementById(TOAST_CONTAINER_ID);
  if (el) return el;
  el = document.createElement('div');
  el.id = TOAST_CONTAINER_ID;
  el.className = 'fixed top-4 right-4 z-[999] flex flex-col gap-2';
  document.body.appendChild(el);
  return el;
}

export function showToast(message, type = 'success', duration = 4000) {
  const container = ensureContainer();
  const toast = document.createElement('div');
  const base = 'px-4 py-2 rounded shadow text-sm text-white opacity-0 translate-y-2 transition-all duration-200';
  const color = type === 'error' ? 'bg-red-600' : type === 'warn' ? 'bg-yellow-600' : 'bg-green-600';
  toast.className = `${base} ${color}`;
  toast.textContent = message;
  container.appendChild(toast);

  // Trigger fade-in
  requestAnimationFrame(() => {
    toast.classList.remove('opacity-0', 'translate-y-2');
    toast.classList.add('opacity-100', 'translate-y-0');
  });

  // Auto-remove
  setTimeout(() => {
    toast.classList.add('opacity-0', 'translate-y-2');
    setTimeout(() => toast.remove(), 200);
  }, duration);
} 