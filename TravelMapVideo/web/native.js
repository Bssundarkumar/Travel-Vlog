// Bridge to the iPhone app: saving to Photos, sharing, keeping the screen on, address search, landmark photos and trip recording. In a browser it does nothing.
{
  const native = window.webkit?.messageHandlers?.native, call = m => native.postMessage(m);
  if (native) {
    const base64 = b => new Promise((y, n) => { const r = new FileReader(); r.onload = () => y(r.result.slice(r.result.indexOf(',') + 1)); r.onerror = () => n(r.error); r.readAsDataURL(b); });
    const send = async (op, { filename, data }) => {
      const blob = data instanceof Blob ? data : new Blob([data]), STEP = 3 * 512 * 1024; // sent in pieces, so a long video never sits in memory twice
      try {
        await call({ op: 'begin', name: filename });
        for (let i = 0; i < blob.size; i += STEP) await call({ op: 'chunk', data: await base64(blob.slice(i, i + STEP)) });
        await call({ op }); return { status: 'done' };
      } catch (e) { const text = String(e?.message || e); throw { code: /denied/.test(text) ? 'declined' : 'unavailable', message: text }; }
    };
    window.nativePlaces = q => call({ op: 'places', q }); // Apple Maps; rejects when offline
    window.nativeLandmark = p => call({ op: 'landmark', name: p.name, lat: p.lat, lng: p.lng }); // { data: base64 JPEG, credit } or null
    const save = f => send('finish', f);
    window.nativeShare = f => send('share', f); // the share sheet; rejects with 'cancelled' when closed
    window.nativeRec = { start: () => call({ op: 'rec-start' }), stop: () => call({ op: 'rec-stop' }), clear: () => call({ op: 'rec-clear' }), status: () => call({ op: 'rec-status' }), points: () => call({ op: 'rec-points' }) };
    window.claude = { use: async name => name === 'downloads' ? { save } : null };
    const wakeLock = { request: async () => { await call({ op: 'awake', on: true }); return { release: async () => { await call({ op: 'awake', on: false }); } }; } };
    Object.defineProperty(navigator, 'wakeLock', { value: wakeLock, configurable: true });
  }
}
