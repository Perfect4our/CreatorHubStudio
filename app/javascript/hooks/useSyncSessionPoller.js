// useSyncSessionPoller.js
// React hook to poll /api/v1/sync_sessions/:id and expose {status, progress, error}.
// Idempotent: if id is null/undefined, remains inert.
//
import { useEffect, useRef, useState } from "react";
import backoffPoll from "utils/backoffPoll";

function getCSRFToken() {
  const meta = document.querySelector('meta[name="csrf-token"]');
  return meta ? meta.getAttribute("content") : null;
}

export default function useSyncSessionPoller(syncSessionId, opts = {}) {
  const [state, setState] = useState({
    status: null,
    progress: 0,
    error: null,
  });
  const ctlRef = useRef(null);
  const idRef = useRef(syncSessionId || null);

  useEffect(() => {
    idRef.current = syncSessionId || null;
  }, [syncSessionId]);

  useEffect(() => {
    // Clean any prior poller
    if (ctlRef.current) {
      try { ctlRef.current.stop(); } catch (_) {}
      ctlRef.current = null;
    }
    if (!idRef.current) {
      setState({ status: null, progress: 0, error: null });
      return;
    }

    const id = idRef.current;
    const schedule = opts.schedule || [1200, 2000, 3000, 5000];
    const headers = {
      "Accept": "application/json",
      "X-Requested-With": "XMLHttpRequest",
    };
    const csrf = getCSRFToken();
    if (csrf) headers["X-CSRF-Token"] = csrf;

    ctlRef.current = backoffPoll({
      schedule,
      tick: async (signal) => {
        const res = await fetch(`/api/v1/sync_sessions/${encodeURIComponent(id)}`, {
          method: "GET",
          headers,
          signal,
          credentials: "same-origin",
        });
        if (res.status === 404 || res.status === 403) {
          return { shouldStop: true, status: "failed", error: "not_found" };
        }
        const json = await res.json().catch(() => ({}));
        const payload = {
          id: json.id,
          status: json.status || null,
          progress: Number.isFinite(json.progress) ? json.progress : 0,
          error: json.error || null,
        };
        return payload;
      },
      onUpdate: (payload) => {
        setState({
          status: payload.status || null,
          progress: payload.progress ?? 0,
          error: payload.error || null,
        });
      },
      onStop: (finalPayload) => {
        if (finalPayload) {
          setState({
            status: finalPayload.status || state.status,
            progress: finalPayload.progress ?? state.progress,
            error: finalPayload.error || state.error,
          });
        }
      },
    });

    return () => {
      if (ctlRef.current) {
        try { ctlRef.current.stop(); } catch (_) {}
        ctlRef.current = null;
      }
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [syncSessionId]);

  return state; // { status, progress, error }
}
