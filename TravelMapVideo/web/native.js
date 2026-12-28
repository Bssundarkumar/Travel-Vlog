// Bridge to the iPhone app: saving to Photos, sharing, keeping the screen on, address search, landmark photos, close-up map tiles, street routes and trip recording. In a browser it does nothing.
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
    window.nativeEmit = (type, data) => call({ op: 'event', type, data }).catch(() => {}); // news for the SwiftUI screens
    window.nativePlaces = q => call({ op: 'places', q }); // Apple Maps; rejects when offline
    // An Apple Maps satellite tile as a 512 px JPEG Blob, or null; needs a connection. It comes as a plain file from the
    // app (BundledFiles), not as base64 text through the bridge, which took encoding, copying and decoding per tile.
    window.nativeTile = (z, x, y, kind = 'satellite') => fetch(`tile/${z}/${x}/${y}.jpg?map=${kind}`).then(r => r.ok ? r.blob() : null);
    window.nativeTilesWarm = (keys, map = 'satellite') => call({ op: 'tiles-warm', keys, map }).catch(() => {}); // fetches these tiles ahead, newest list wins; [] stops
    window.nativeRoute = ({ a, b, how }) => call({ op: 'route', a: [a.lat, a.lng], b: [b.lat, b.lng], how }); // { path: [lng, lat, ...], km } along the streets, or null
    window.nativeLookAround = p => call({ op: 'lookaround', lat: p.lat, lng: p.lng }); // { data: base64 JPEG, credit } or null where Look Around has no imagery
    window.nativeSpot = p => call({ op: 'spot', lat: p.lat, lng: p.lng }); // { name, area, cc, country } of the sight or street there, from Apple Maps, or null
    window.nativeLandmark = p => call({ op: 'landmark', name: p.name, lat: p.lat, lng: p.lng }); // { data: base64 JPEG, credit } or null
    const save = f => send('finish', f);
    window.nativeShare = f => send('share', f); // the share sheet; rejects with 'cancelled' when closed
    // the iPhone's own photo picker: [{ meta: { lat, lng, at }, load(): Promise<Blob> }], small JPEGs made on demand
    window.nativePick = async limit => (await call({ op: 'pick', limit }) || []).map(({ id, ...meta }) => ({ meta, load: async () => { const b = await call({ op: 'pick-image', id, size: 1600 }); if (!b) throw Error('unreadable'); return (await fetch('data:image/jpeg;base64,' + b)).blob(); } }));
    window.nativePickDone = () => call({ op: 'pick-clear' }).catch(() => {});
    window.nativeRec = { start: () => call({ op: 'rec-start' }), stop: () => call({ op: 'rec-stop' }), clear: () => call({ op: 'rec-clear' }), status: () => call({ op: 'rec-status' }), points: () => call({ op: 'rec-points' }) };
    window.claude = { use: async name => name === 'downloads' ? { save } : null };
    const wakeLock = { request: async () => { await call({ op: 'awake', on: true }); return { release: async () => { await call({ op: 'awake', on: false }); } }; } };
    Object.defineProperty(navigator, 'wakeLock', { value: wakeLock, configurable: true });
  }
}
