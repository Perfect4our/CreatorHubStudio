// backoffPoll.js
// Generic exponential-backoff poller with visibility pause and abort support.
// Idempotent by design; the caller owns lifecycle via the returned controller.
//
// Usage:
//   const ctl = backoffPoll({
//     tick: async (signal) => { ... return {shouldStop, result} },
//     onUpdate: (data) => {},
//     onStop:   (final) => {},
//     schedule: [1200, 2000, 3000, 5000],
//   });
//   // later: ctl.stop()
//

let __activePollers = new Set();

export default function backoffPoll({
  tick,
  onUpdate,
  onStop,
  schedule = [1200, 2000, 3000, 5000],
}) {
  if (typeof tick !== "function") throw new Error("backoffPoll: tick is required");
  let aborted = false;
  let stopped = false;
  let idx = 0;
  const abortController = new AbortController();

  const visibilityHandler = () => {
    // No-op here; we check document.hidden before each wait.
  };
  document.addEventListener("visibilitychange", visibilityHandler);

  __activePollers.add(abortController);

  const stop = (finalPayload) => {
    if (stopped) return;
    stopped = true;
    abortController.abort();
    document.removeEventListener("visibilitychange", visibilityHandler);
    __activePollers.delete(abortController);
    if (typeof onStop === "function") onStop(finalPayload);
  };

  const loop = async () => {
    try {
      // One tick
      const res = await tick(abortController.signal);
      if (res && typeof onUpdate === "function") onUpdate(res);
      if (res && (res.shouldStop === true || res.status === "succeeded" || res.status === "failed")) {
        return stop(res);
      }
      // Wait according to backoff schedule; pause if tab hidden
      const delay = schedule[Math.min(idx, schedule.length - 1)] || 5000;
      idx += 1;
      await waitWithVisibility(delay, abortController.signal);
      if (!stopped && !aborted) loop();
    } catch (e) {
      if (aborted || stopped) return;
      // Network or transient error → keep backing off
      const delay = schedule[Math.min(idx, schedule.length - 1)] || 5000;
      idx += 1;
      try {
        await waitWithVisibility(delay, abortController.signal);
        if (!stopped) loop();
      } catch (_) {
        // aborted
      }
    }
  };

  loop();

  return {
    stop,
    get aborted() { return aborted; },
    abort() { aborted = true; stop(); },
  };
}

async function waitWithVisibility(ms, signal) {
  // If hidden, poll more slowly by waiting an extra cycle until visible.
  const base = ms;
  if (document.hidden) {
    await sleep(base, signal);
    // still hidden? wait one more capped cycle
    if (document.hidden) await sleep(Math.min(base * 2, 8000), signal);
    return;
  }
  await sleep(base, signal);
}

function sleep(ms, signal) {
  return new Promise((resolve, reject) => {
    const id = setTimeout(() => {
      resolve();
    }, ms);
    const onAbort = () => {
      clearTimeout(id);
      reject(new DOMException("Aborted", "AbortError"));
    };
    if (signal) {
      if (signal.aborted) return onAbort();
      signal.addEventListener("abort", onAbort, { once: true });
    }
  });
}
