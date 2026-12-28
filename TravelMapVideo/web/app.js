{
const $ = i => document.getElementById(i), esc = s => String(s ?? '').replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const RIDES = {
  plane: ['Plane', 'M12 3c1 0 1.5 1 1.5 2.500V9l7.500 4.500v2l-7.500-2.300V18l2.500 1.800V21L12 20l-4 1v-1.200L10.500 18v-4.800L3 15.500v-2L10.500 9V5.500C10.500 4 11 3 12 3z'],
  car: ['Car', 'M4 16.500v-4l2-5.500h12l2 5.500v4zM4 12.500h16M6 16.500V19M18 16.500V19M7.200 14.500h.1M16.700 14.500h.1'],
  bus: ['Bus', 'M5 4h14v14H5zM5 12.500h14M12 4v8.500M7.500 18v2M16.500 18v2M8 15.300h.1M16 15.300h.1'],
  train: ['Train', 'M7 3.500h10a2 2 0 0 1 2 2V15a2.500 2.500 0 0 1-2.500 2.500h-9A2.500 2.500 0 0 1 5 15V5.500a2 2 0 0 1 2-2zM5 11h14M8.500 14.300h.1M15.500 14.300h.1M8.500 17.500 6.500 21M15.500 17.500l2 3.500'],
  bike: ['Motorbike', 'M5.500 13.500a3.300 3.300 0 1 0 .1 0M18.500 13.500a3.300 3.300 0 1 0 .1 0M5.500 16.800h5.500l3.500-6H8.500L5.500 16.800M14 6.500h2.500l2 10.300'],
  cycle: ['Bicycle', 'M5.500 13.500a3.300 3.300 0 1 0 .1 0M18.500 13.500a3.300 3.300 0 1 0 .1 0M5.500 16.800 9.500 10h6.500l-4 6.800H5.500M12 16.800 8.500 7.500M7 7.500h3M16 10l2.500 6.800M14.500 6.500h2l-.500 3.500'],
  scooter: ['Scooter', 'M6 15.500a2.500 2.500 0 1 0 .1 0M18 15.500a2.500 2.500 0 1 0 .1 0M8.500 18h6.500l2-7.500M17 10.500l-1.500-5H18M4 16c0-3 2-4.500 5-4.500h3l2 2.500'],
  ship: ['Ship', 'M3.500 14 12 11l8.500 3-2.300 5.500H5.800zM6.500 12.800V8h11v4.800M10 8V4.500h4V8M3 21.500c1.500-1 3-1 4.500 0s3 1 4.500 0 3-1 4.500 0 3 1 4.500 0'],
  walk: ['Walk', 'M13 3.200a1.500 1.500 0 1 0 .1 0M12.500 8 10 13.500l3 2.500.5 5M10.500 14.500 8 21M12.500 8l1.500 3 3 1M12.500 8 9 9.500 8 12.500']
};
const COLORS = [['#ff4b2e', 'Coral'], ['#ffc21a', 'Yellow'], ['#19b8e6', 'Sky blue'], ['#e0338a', 'Pink'], ['#7bd12e', 'Lime']];
// In the iPhone app the SwiftUI screens drive this page (see window.TV at the end) and hear about changes as events.
const host = document.documentElement.dataset.host === 'native', emit = (type, data) => { if (host) window.nativeEmit?.(type, data); };
let pingT, sent = '', token = '';
const ping = () => { if (!host) return; clearTimeout(pingT); pingT = setTimeout(() => { const j = JSON.stringify(trip); if (j !== sent) { sent = j; emit('trip', { token, trip }); } emit('state', state()); }, 60); };
let tickT = 0; const tick = force => { if (!host) return; const n = performance.now(); if (!force && n - tickT < 200) return; tickT = n; emit('playback', { now, dur: tl?.dur || 0, playing }); };
$('sw').innerHTML = COLORS.map(([c, n], i) => `<label style="--c:${c}" title="${n}"><input type="radio" name="color" value="${c}" id="c${i}" aria-label="${n}"></label>`).join('');

/* ---------- worker ---------- */
const worker = new Worker('worker.js'), asks = new Map(); let seq = 0;
worker.onerror = () => { for (const [, n] of asks.values()) n(Error('worker')); asks.clear(); };
worker.onmessage = ({ data: m }) => { const [y, n] = asks.get(m.id) || []; asks.delete(m.id); m.err ? n?.(Error(m.err)) : y?.(m.ok); };
const ask = d => new Promise((y, n) => { asks.set(++seq, [y, n]); worker.postMessage({ id: seq, ...d }); });

/* ---------- trip ---------- */
const S = (name, area, cc, country, lat, lng) => ({ name, area, cc, country, lat, lng });
const sample = () => ({ title: 'Two weeks around the Med', unit: 'km', pace: 'normal', color: '#ff4b2e', sample: true, shots: [], modes: ['train', 'car', 'ship', 'plane'], stops: [S('Lisbon', '', 'PT', 'Portugal', 38.717, -9.133), S('Madrid', '', 'ES', 'Spain', 40.417, -3.703), S('Barcelona', 'Catalonia', 'ES', 'Spain', 41.389, 2.159), S('Rome', 'Lazio', 'IT', 'Italy', 41.892, 12.511), S('Athens', '', 'GR', 'Greece', 37.984, 23.728)] });
const KEY = 'travel-map-video:trip'; let trip, open = -1, routes = [], tl = null, now = 0, playing = false, locked = false, version = 0;
const num = (x, m) => Number.isFinite(x) && Math.abs(x) <= m, str = (x, n = 80) => typeof x === 'string' ? x.slice(0, n) : '';
const clean = t => ({ title: str(t.title, 60), unit: t.unit === 'mi' ? 'mi' : 'km', pace: ['quick', 'slow'].includes(t.pace) ? t.pace : 'normal', color: COLORS.some(c => c[0] === t.color) ? t.color : COLORS[0][0], sample: !!t.sample, face: !!t.face, ...(['hike', 'bike'].includes(t.kind) ? { kind: t.kind } : {}), built: !!t.built, recorded: !!t.recorded, shots: (Array.isArray(t.shots) ? t.shots : []).filter(s => typeof s?.id === 'string').slice(0, 30).map(s => ({ id: s.id, ...(num(s.at, 1e14) ? { at: s.at } : {}), ...(num(s.lat, 84) && num(s.lng, 180) ? { lat: s.lat, lng: s.lng } : {}) })),
  ...(num(t.len, 600) && t.len >= 10 ? { len: Math.round(t.len) } : {}), map: ['hybrid', 'standard'].includes(t.map) ? t.map : 'satellite', style: Engine.STYLES.includes(t.style) ? t.style : 'classic', shape: Engine.SHAPES.includes(t.shape) ? t.shape : 'tall', reveal: Engine.REVEALS.includes(t.reveal) ? t.reveal : 'stack',
  tracks: Object.fromEntries(Object.entries(t.tracks && typeof t.tracks === 'object' ? t.tracks : {}).filter(([k, v]) => Array.isArray(v?.path) && v.path.length >= 4 && v.path.length <= 4000 && v.path.every(Number.isFinite) && num(v.km, 4e4)).slice(0, 30).map(([k, v]) => [k, { path: v.path, km: v.km, ...(num(v.h, 1e4) ? { h: v.h } : {}), ...(Array.isArray(v.alt) && v.alt.length === v.path.length / 2 && v.alt.every(a => num(a, 1e4)) && num(v.up, 1e5) && num(v.top, 1e4) ? { alt: v.alt, up: v.up, top: v.top } : {}) }])),
  captions: Object.fromEntries(Object.entries(t.captions && typeof t.captions === 'object' ? t.captions : {}).filter(([k, v]) => typeof v === 'string' && v.trim()).slice(0, 60).map(([k, v]) => [k, v.slice(0, 40)])),
  times: Object.fromEntries(Object.entries(t.times && typeof t.times === 'object' ? t.times : {}).filter(([k, v]) => num(v, 1e14)).slice(0, 200)),
  credits: Object.fromEntries(Object.entries(t.credits && typeof t.credits === 'object' ? t.credits : {}).filter(([k, v]) => typeof v === 'string').slice(0, 60).map(([k, v]) => [k, v.slice(0, 120)])),
  modes: t.modes.map(m => RIDES[m] ? m : 'car'), stops: t.stops.map(s => ({ name: str(s?.name), area: str(s?.area), cc: str(s?.cc, 3), country: str(s?.country), ...(num(s?.lat, 85) && num(s?.lng, 180) ? { lat: s.lat, lng: s.lng } : {}), ...(num(s?.at, 1e14) ? { at: s.at } : {}), ...(s?.atSet ? { atSet: true } : {}), via: !!s?.via, photos: Array.isArray(s?.photos) ? s.photos.filter(x => typeof x === 'string').slice(0, 5) : [] })) });
const valid = t => t && Array.isArray(t.stops) && t.stops.length > 1 && Array.isArray(t.modes) && t.modes.length === t.stops.length - 1;
const hot = window.claude?.hot;
function boot(d) { let t = d?.trip; if (!valid(t)) try { t = JSON.parse(localStorage.getItem(KEY)); } catch {} trip = valid(t) ? clean(t) : sample(); fields(); list(); changed(true); loadPhotos(); }
hot?.snapshot?.(() => ({ trip }));
const store = () => { if (!host) try { localStorage.setItem(KEY, JSON.stringify(trip)); } catch {} ping(); }; // the app saves trips itself
// The same place in the trip as it is now: while photos were being read, an edit from the app may have replaced the trip.
const current = s => trip.stops.includes(s) ? s : trip.stops.find(q => placed(q) && q.lat === s.lat && q.lng === s.lng && q.name === s.name);
const placed = s => Number.isFinite(s.lat) && Number.isFinite(s.lng), isVia = i => i > 0 && i < trip.stops.length - 1 && trip.stops[i].via;
const where = s => [...new Set([s.area, s.country])].filter(x => x && !(x === s.name || (x === s.area && x.includes(s.name)))).join(', ');
const fmt = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;

function fields() { $('title').value = trip.title; for (const k of ['pace', 'unit', 'color', 'style', 'shape', 'reveal']) { const e = document.querySelector(`input[name=${k}][value="${trip[k]}"]`); if (e) e.checked = true; } }
const ymd = t => new Date(t).toISOString().slice(0, 10); // dates are kept as noon UTC of the local day, like photo times
function list() {
  $('note').textContent = trip.sample ? 'This is a sample trip. Change any place, or start a new trip.' : trip.recorded ? 'Made from your recorded route. Check the place names, and tap a route to change the vehicle: those are guesses.' : trip.built ? 'Built from your photos. Check the places, and pick the vehicle you used: those are guesses.' : 'Type a town, or paste a Google Maps link or coordinates.';
  const n = trip.stops.length;
  $('list').innerHTML = trip.stops.map((s, i) => { const v = isVia(i), last = i === n - 1;
    return `<li><div class="stop${v ? ' via' : ''}" data-i="${i}"><span class="dot"></span><div class="in"><input id="s${i}" value="${esc(s.name)}" placeholder="${i ? 'Next place' : 'Where does it start?'}" aria-label="Place ${i + 1}" autocomplete="off" autocorrect="off" autocapitalize="words" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="g${i}">
<small></small><label class="when"><span>Date</span><input type="date" id="d${i}" data-i="${i}" value="${s.at ? ymd(s.at) : ''}" aria-label="Date you were in ${esc(s.name) || 'this place'}"></label></div><button class="more" id="m${i}" aria-label="Options for ${esc(s.name) || 'this place'}" aria-expanded="${open === i}"><svg viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg></button>
${open === i ? `<div class="tools"><button data-a="rename" ${placed(s) ? '' : 'disabled'}>Rename on video</button>${i && !last ? `<button data-a="via">${s.via ? 'Stop here' : 'Only pass through'}</button>` : ''}<button data-a="up" ${i ? '' : 'disabled'}>Move up</button><button data-a="down" ${last ? 'disabled' : ''}>Move down</button><button data-a="insert">Add a place after</button><button data-a="del" ${n < 3 ? 'disabled' : ''}>Remove</button></div>` : ''}</div>
${placed(s) && !v ? `<div class="pics" data-i="${i}">${(s.photos || []).filter(k => pics.has(k)).map((k, n) => `<button data-k="${esc(k)}" aria-label="Remove photo ${n + 1} of ${esc(s.name)}"><img src="${pics.get(k).url}" alt=""><b aria-hidden="true">×</b></button>`).join('')}${(s.photos || []).length < MAX ? `<button class="addp" id="f${i}" aria-label="Add photos of ${esc(s.name)}">${s.photos?.length ? '+' : 'Add photos'}</button>` : ''}</div>${(s.photos || []).some(k => pics.has(k)) ? `<div class="caps">${s.photos.filter(k => pics.has(k)).map((k, n) => `<label><img src="${pics.get(k).url}" alt=""><input class="cap" data-k="${esc(k)}" maxlength="40" value="${esc(trip.captions?.[k] || '')}" placeholder="Caption under photo ${n + 1} (optional)" aria-label="Caption for photo ${n + 1} of ${esc(s.name)}" autocomplete="off"></label>`).join('')}</div>` : ''}` : ''}${last ? '' : `<div class="go${v ? ' thin' : ''}" data-i="${i}"><div>${v ? '' : `<div class="ride" role="radiogroup" aria-label="How you travelled from ${esc(s.name) || 'this place'}">${Object.entries(RIDES).map(([k, [t, d]]) => `<label title="${t}"><input type="radio" name="r${i}" id="r${i}${k}" value="${k}" aria-label="${t}" ${trip.modes[i] === k ? 'checked' : ''}><svg viewBox="0 0 24 24" aria-hidden="true"><path d="${d}"/></svg></label>`).join('')}</div>`}<p class="km"></p></div></div>`}</li>`; }).join('');
  hints();
}
function hints() {
  trip.stops.forEach((s, i) => { const b = document.querySelector(`.stop[data-i="${i}"] .in`); if (!b) return; const e = b.querySelector('small'), miss = !placed(s) && s.name; b.classList.toggle('bad', !!miss); e.classList.toggle('err', !!miss);
    e.textContent = miss ? s.err || 'Pick a match from the list, or paste a Google Maps link.' : placed(s) ? (isVia(i) ? 'Passing through. ' : '') + where(s) : ''; });
  document.querySelectorAll('.go').forEach(g => { const i = +g.dataset.i, r = routes[i], p = g.querySelector('.km'); p.textContent = r ? Engine.dist({ unit: trip.unit }, r.km) : ''; if (r?.note) { const s = document.createElement('small'); s.textContent = r.note + ' Add a place on the way and set it to "Only pass through" to shape it.'; p.append(s); } });
}

/* ---------- photos: kept in this browser only ---------- */
const pics = new Map(); let photoFor = -1;
// "photos" holds each picture (at most 1200 px), "thumbs" its 112 px square preview, so opening a trip doesn't decode every picture
const db = new Promise(y => { try { const q = indexedDB.open('travel-map-video', 2); q.onupgradeneeded = () => { for (const n of ['photos', 'thumbs']) if (!q.result.objectStoreNames.contains(n)) q.result.createObjectStore(n); }; q.onsuccess = () => y(q.result); q.onerror = q.onblocked = () => y(null); } catch { y(null); } });
const idb = (mode, f, name = 'photos') => db.then(d => d && new Promise(y => { try { const q = f(d.transaction(name, mode).objectStore(name)); q.onsuccess = () => y(q.result); q.onerror = () => y(null); } catch { y(null); } }));
const forget = id => { idb('readwrite', o => o.delete(id)); idb('readwrite', o => o.delete(id), 'thumbs'); };
async function picture(blob) { if (blob?.load) blob = blob.blob ||= await blob.load(); const u = URL.createObjectURL(blob), im = new Image(); im.src = u; try { await im.decode(); } finally { URL.revokeObjectURL(u); } const k = Math.min(1, 1200 / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement('canvas'); c.width = Math.max(1, Math.round(im.naturalWidth * k)); c.height = Math.max(1, Math.round(im.naturalHeight * k)); c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); return c; }
const each = async (list, n, f) => { let i = 0; await Promise.all(Array.from({ length: Math.min(n, list.length) }, async () => { while (i < list.length) { const k = i++; await f(list[k], k); } })); }; // a few at a time, so big batches don't stall
const inUse = []; // decoded photos, oldest first
function hold(id, blob, c, url) { // c: the decoded picture, or with url its stored preview
  let t = c; if (!url) { const k = 112 / Math.min(c.width, c.height); t = document.createElement('canvas'); t.width = t.height = 112; t.getContext('2d').drawImage(c, (112 - c.width * k) / 2, (112 - c.height * k) / 2, c.width * k, c.height * k); url = t.toDataURL('image/jpeg', .8); idb('readwrite', o => o.put(url, id), 'thumbs'); c.width = 0; }
  const p = { url, im: null, wait: null, get: () => p.im, load: () => p.im ? Promise.resolve() : p.wait ||= picture(blob).then(c => { p.im = c; inUse.push(p); while (inUse.length > 6) { const o = inUse.shift(); o.im.width = o.im.height = 0; o.im = null; } paint(); }).catch(() => {}).finally(() => p.wait = null) };
  p.thumb = t; p.credit = trip.credits?.[id]; pics.set(id, p);
}
// A few photos at a time, from their stored previews: opening a trip used to decode every full picture at once.
async function loadPhotos() { const ids = new Set([...trip.stops.flatMap(s => s.photos || []), ...trip.shots.map(s => s.id)]); if (ids.size) { await each([...ids].filter(i => !pics.has(i)), 4, async id => { const [b, u] = await Promise.all([idb('readonly', o => o.get(id)), idb('readonly', o => o.get(id), 'thumbs')]); if (b) try { if (typeof u === 'string') { const im = new Image(); im.src = u; await im.decode(); hold(id, b, im, u); } else hold(id, b, await picture(b)); } catch {} }); trip.stops.forEach(s => { if (s.photos) s.photos = s.photos.filter(i => pics.has(i)); }); trip.shots = trip.shots.filter(s => pics.has(s.id)); list(); changed(); }
  if (host) return; // the app keeps many trips; it removes unused photos itself (TV.purge)
  const keys = await idb('readonly', o => o.getAllKeys()); for (const k of keys || []) if (!ids.has(k) && !pics.has(k)) forget(k); }
$('files').onchange = async e => { const fs = [...e.target.files]; let s = trip.stops[photoFor]; e.target.value = ''; if (!s || !fs.length) return; const room = MAX - (s.photos?.length || 0); let bad = 0;
  const add = $('f' + trip.stops.indexOf(s)), ids = []; let done = 0; if (add) add.textContent = `Adding 0 of ${Math.min(room, fs.length)}`;
  await each(fs.slice(0, room), 3, async (f, i) => { try { const c = await picture(f), id = crypto.randomUUID?.() || Date.now() + '-' + Math.random(), b = await new Promise(y => c.toBlob(y, 'image/jpeg', .9)); if (!b) throw Error('encode'); hold(id, b, c); idb('readwrite', o => o.put(b, id)); ids[i] = id; const at = (await gps(f).catch(() => null))?.at; if (at) trip.times = { ...trip.times, [id]: at }; } catch { bad++; } if (add) add.textContent = `Adding ${++done} of ${Math.min(room, fs.length)}`; });
  const here = current(s); if (here && ids.some(Boolean)) { here.photos = [...(here.photos || []), ...ids.filter(Boolean)].slice(0, MAX); trip.sample = false; } s = here || s;
  list(); changed().then(() => { const i = trip.stops.indexOf(s), n = tl?.stops.findIndex(q => q.name === s.name && q.lat === s.lat && q.pics.length), p = n >= 0 && tl.ph.find(p => p.type === 'stop' && p.i === n); if (p) { pause(); now = Math.min(p.b - .9, p.a + 1.4); play.used = 1; paint(); } });
  note(bad ? 'That picture couldn\'t be opened. Try a JPEG or PNG.' : fs.length > room ? 'Each place holds up to 5 photos.' : ''); };

// On iPhone, photos come from the native picker (fast: no full-size copies). Elsewhere, from a file input.
async function pickInto(input, limit) { if (limit <= 0) return note('There\'s no room for more photos here.');
  if (!window.nativePick) return $(input).click();
  let items; try { items = await window.nativePick(limit); } catch { return $(input).click(); }
  if (items.length) await $(input).onchange({ target: { files: items, set value(v) {} } }); window.nativePickDone(); }
/* ---------- trip photos: placed by the location saved inside each picture ---------- */
const MAX = 5, KM = (a, b, c, d) => { const r = Math.PI / 180, s = Math.sin((d - b) * r / 2), t = Math.sin((c - a) * r / 2); return 12742 * Math.asin(Math.min(1, Math.sqrt(s * s + Math.cos(b * r) * Math.cos(d * r) * t * t))); };
async function gps(file) { // place and time from the EXIF block of a JPEG or HEIC; null if neither was saved
  if (file?.meta) return 'lat' in file.meta || file.meta.at ? file.meta : null;
  let seen = null;
  for (const part of [file.slice(0, 262144), file.size > 262144 && !/jpe?g/i.test(file.type) ? file : null]) { if (!part) continue; const b = new Uint8Array(await part.arrayBuffer());
    for (let i = 0; i < b.length - 20; i++) if (b[i] === 69 && b[i + 1] === 120 && b[i + 2] === 105 && b[i + 3] === 102 && !b[i + 4] && !b[i + 5]) { try { const r = tiff(new DataView(b.buffer, i + 6)); if (r) { if ('lat' in r) return r; seen ||= r; } } catch {} } }
  return seen;
}
function tiff(v) {
  const le = v.getUint16(0) === 0x4949; if (!le && v.getUint16(0) !== 0x4d4d) return null; const u2 = o => v.getUint16(o, le), u4 = o => v.getUint32(o, le);
  const dir = o => Object.fromEntries(Array.from({ length: u2(o) }, (_, i) => [u2(o + 2 + i * 12), o + 2 + i * 12])), top = dir(u4(4)), out = {};
  const text = t => { const n = u4(t + 4), o = n > 4 ? u4(t + 8) : t + 8; let s = ''; for (let i = 0; i < n; i++) s += String.fromCharCode(v.getUint8(o + i)); return s; };
  try { const x = top[0x8769] ? dir(u4(top[0x8769] + 8)) : {}, t = x[0x9003] || x[0x9004] || top[0x132], m = t && text(t).match(/(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)/), z = (x[0x9011] || x[0x9010]) && text(x[0x9011] || x[0x9010]).match(/([+-])(\d\d):(\d\d)/);
    if (m && +m[1] > 1980) out.at = Date.UTC(m[1], m[2] - 1, m[3], m[4], m[5], m[6]) - (z ? (z[1] === '-' ? -1 : 1) * (z[2] * 60 + +z[3]) * 6e4 : 0); } catch {}
  try { const g = dir(u4(top[0x8825] + 8)), deg = (t, ref) => { const o = u4(t + 8), x = [0, 1, 2].map(i => { const n = u4(o + i * 8), d = u4(o + i * 8 + 4); return d ? n / d : i ? 0 : NaN; }), s = String.fromCharCode(v.getUint8(ref + 8)); return (x[0] + x[1] / 60 + x[2] / 3600) * (s === 'S' || s === 'W' ? -1 : 1); };
    const lat = deg(g[2], g[1]), lng = deg(g[4], g[3]); if (Math.abs(lat) <= 84 && Math.abs(lng) <= 180 && (lat || lng)) Object.assign(out, { lat, lng }); } catch {}
  return 'lat' in out || out.at ? out : null;
}
// Every spot a photo could belong to, with a cost: in town, along a journey, or a day trip from a stop.
// "In town" and "near the end of a journey" shrink with short journeys (at most 12 and 15 km), so on a trip inside one
// town a photo taken on the way shows on that journey instead of at the first place.
function options(s, stops, legs) {
  const o = [], cos = Math.cos(s.lat * Math.PI / 180); let far = 1e9;
  const on = legs.map(l => { const p = l.path; let run = 0, dl = 1e9, into = 0; for (let j = 2; j < p.length; j += 2) { const X = s.lng + Math.round((p[j] - s.lng) / 360) * 360, ax = (p[j - 2] - X) * cos, ay = p[j - 1] - s.lat, ux = (p[j] - p[j - 2]) * cos, uy = p[j + 1] - p[j - 1], L = ux * ux + uy * uy, k = L ? Math.max(0, Math.min(1, -(ax * ux + ay * uy) / L)) : 0, d = Math.hypot(ax + k * ux, ay + k * uy) * 111.2, len = KM(p[j - 2], p[j - 1], p[j], p[j + 1]); if (d < dl) { dl = d; into = run + k * len; } run += len; } return { dl, into, run }; });
  stops.forEach((q, i) => { const d = KM(s.lng, s.lat, q.lng, q.lat), town = Math.min(12, .3 * Math.min(...[on[i - 1], on[i]].filter(Boolean).map(l => l.run), 40)); far = Math.min(far, d); if (d <= 150) o.push({ stop: i, n: 2 * i, c: (d <= town ? 0 : 8) + d / 10 }); });
  on.forEach(({ dl, into, run }, i) => { const edge = Math.min(15, .2 * run);
    far = Math.min(far, dl); if (dl <= 75) { if (into > edge && into < run - edge) o.push({ leg: i, into, n: 2 * i + 1, c: 2 + dl / 10 }); else o.push({ stop: into <= edge ? i : i + 1, n: 2 * (into <= edge ? i : i + 1), c: 7 + dl / 10 }); } });
  return o.length ? o : [{ why: `Taken ${Math.round(far).toLocaleString('en-US')} km from your route` }];
}
// Photos with a time are placed together, so their order follows the trip: a road driven both ways gets the right pass.
function placeShots(shots, stops, legs) {
  const res = shots.map(s => placed(s) ? options(s, stops, legs) : [{ why: 'No location saved in this photo' }]), best = res.map(o => o.reduce((a, b) => (b.c ?? 0) < (a.c ?? 0) - .02 ? b : a));
  const T = shots.map((s, i) => i).filter(i => shots[i].at && !res[i][0].why).sort((a, b) => shots[a].at - shots[b].at); let prev = null; const back = [];
  T.forEach((i, k) => { const cur = res[i].map(o => { let m = 0, f = -1; if (prev) { m = 1e9; prev.forEach((q, j) => { const v = q.v + (o.n < q.o.n ? 5 : 0) + (o.leg !== undefined && o.leg === q.o.leg && o.into < q.o.into - 20 ? 5 : 0); if (v < m - 1e-9) { m = v; f = j; } }); } return { o, v: m + o.c, f }; }); back.push(cur); prev = cur; });
  if (T.length) { let j = 0; back.at(-1).forEach((q, i) => { if (q.v < back.at(-1)[j].v - 1e-9) j = i; }); for (let k = T.length - 1; k >= 0; k--) { best[T[k]] = back[k][j].o; j = back[k][j].f; } }
  return best;
}
/* ---------- a whole trip from a pile of photos ---------- */
const reads = async (files, tick) => { const out = []; let n = 0; for (let i = 0; i < files.length; i += 6) { out.push(...await Promise.all(files.slice(i, i + 6).map(async f => ({ f, ...await gps(f).catch(() => null) })))); tick(n = Math.min(files.length, i + 6)); } return out; };
// How far apart two places must be scales with the whole trip: towns 25 km apart on a road trip, sights a few hundred
// metres apart on a day in one city (R is about an eighth of the area the photos cover).
async function plan(ph) { // ph: photos with place and time, oldest first
  const lats = ph.map(p => p.lat), lngs = ph.map(p => p.lng), ext = KM(Math.min(...lngs), Math.min(...lats), Math.max(...lngs), Math.max(...lats));
  const R = Math.max(.35, Math.min(25, ext / 8)), local = R < 25, k = R / 25;
  let C = []; const add = p => { const c = C.at(-1); if (c && KM(c.lng, c.lat, p.lng, p.lat) < R) { c.p.push(p); const n = c.p.length; c.lat += (p.lat - c.lat) / n; c.lng += (p.lng - c.lng) / n; } else C.push({ lat: p.lat, lng: p.lng, p: [p] }); }; ph.forEach(add);
  const D = (a, b) => KM(a.lng, a.lat, b.lng, b.lat);
  for (let i = 1; i < C.length - 1; i++) if (D(C[i - 1], C[i + 1]) < R && D(C[i], C[i - 1]) < 80 * k) { C[i - 1].p.push(...C[i + 1].p); C.splice(i, 2); i = Math.max(0, i - 2); } // out and back the same way: a day trip
  for (let i = C.length - 2; i > 0; i--) if (C[i].p.length < 3 && D(C[i - 1], C[i]) + D(C[i], C[i + 1]) < 1.12 * D(C[i - 1], C[i + 1]) && C[i].p.at(-1).at - C[i].p[0].at < (local ? 9e5 : 36e5 * 3) && (local || C[i + 1].p[0].at - C[i - 1].p.at(-1).at < 36e5 * (3 + D(C[i - 1], C[i + 1]) / 60))) C.splice(i, 1); // a pause on the way (in a city, under 15 minutes); on a road trip only if you went straight on, not a night or more there
  while (C.length > 12) { let k = 1; for (let i = 1; i < C.length - 1; i++) if (C[i].p.length < C[k].p.length) k = i; C.splice(k, 1); }
  // In one city the bundled towns would name every place the same, so Apple Maps names the sight or street, and the pin stays where the photos were taken.
  const name = async c => { const at = { lat: c.lat, lng: c.lng }; if (local && window.nativeSpot) { const t = await window.nativeSpot(at).catch(() => null); if (t?.name) return { ...t, ...at }; } const t = await ask({ spot: at }).catch(() => null); return t ? (local ? { ...t, ...at } : t) : { name: 'My place', area: '', cc: '', country: '', ...at }; };
  const S = []; for (const c of C) { const t = await name(c), last = S.at(-1); if (last && last.s.name === t.name && last.s.cc === t.cc && (!local || D(last.c, c) < 2 * R)) last.c.p.push(...c.p); else S.push({ s: t, c }); }
  if (S.length < 2) return null;
  // vehicles are guesses; a huge road detour means water in between
  const modes = []; for (let i = 1; i < S.length; i++) { const a = S[i - 1], b = S[i], d = D(a.s, b.s), h = Math.max(.2, (b.c.p[0].at - a.c.p.at(-1).at) / 36e5); let m = d > 700 || d > 120 && d / h > 140 ? 'plane' : d < 4 && d / h < 7 ? 'walk' : 'car'; if (m === 'car') { const r = await routed(a.s, b.s, 'car'); if (r.note || r.km > d * 1.9 + 20) m = d > 300 ? 'plane' : (await routed(a.s, b.s, 'ship')).note ? 'car' : 'ship'; } modes.push(m); }
  const d0 = new Date(ph[0].at), land = [...new Set(S.map(x => x.s.country).filter(Boolean))], when = d0.toLocaleDateString('en-US', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  return { stops: S.map(x => ({ ...x.s, at: x.c.p[0].at, via: false, photos: [] })), modes, title: (land.length && land.length < 3 ? land.join(' and ') + ', ' : '') + when };
}
const spread = (a, n) => a.length <= n ? a : Array.from({ length: n }, (_, i) => a[Math.round(i * (a.length - 1) / (n - 1))]);
$('build').onclick = () => pickInto('buildfiles', 400);
$('buildfiles').onchange = async e => {
  const fs = [...e.target.files].slice(0, 400), btn = $('build'), label = btn.textContent; e.target.value = ''; if (!fs.length) return; btn.disabled = true; const old = structuredClone(trip);
  try {
    const all = await reads(fs, n => btn.textContent = `Reading ${n} of ${fs.length}`), ph = all.filter(p => placed(p) && p.at).sort((a, b) => a.at - b.at);
    if (ph.length < 2) return say(all.some(placed) ? 'These photos have no time saved, so the order of the trip can\'t be worked out.' : 'These photos have no location saved. In your photo picker, look for Options and turn on Location, or pick the originals from your camera.');
    btn.textContent = 'Working out your trip'; const t = await plan(ph); if (!t) return say('These photos are all from one area, so there is no journey to draw. Pick photos from at least two places.');
    const legs = await Promise.all(t.modes.map(async (m, i) => ({ ...await routed(t.stops[i], t.stops[i + 1], m) }))), at = placeShots(ph, t.stops, legs), groups = new Map(); ph.forEach((p, i) => { const o = at[i]; if (o.why) return; const k = o.stop !== undefined ? 's' + o.stop : 'l' + o.leg; groups.set(k, [...(groups.get(k) || []), p]); });
    let use = [...groups].flatMap(([k, g]) => spread(g, k[0] === 's' ? 3 : 4)); if (use.length > 30) use = spread(use, 30); use.sort((a, b) => a.at - b.at); const shots = []; let bad = 0, n = 0;
    const got = []; await each(use, 3, async (p, i) => { try { const c = await picture(p.f), id = crypto.randomUUID?.() || Date.now() + '-' + Math.random(), b = await new Promise(y => c.toBlob(y, 'image/jpeg', .9)); if (!b) throw 0; hold(id, b, c); idb('readwrite', o => o.put(b, id)); got[i] = { id, lat: p.lat, lng: p.lng, at: p.at }; } catch { bad++; } btn.textContent = `Adding ${++n} of ${use.length}`; }); shots.push(...got.filter(Boolean));
    trip = { ...trip, sample: false, built: true, recorded: false, title: t.title.slice(0, 60), stops: t.stops, modes: t.modes, shots }; open = -1; now = .5; say(''); fields(); list(); await changed(); toast(`Trip built with ${shots.length} of ${fs.length} photos`, old); if (bad && !shots.length) say('The trip is ready, but the pictures couldn\'t be opened here. Try JPEG photos.');
  } catch (err) { console.error(err); say('The trip couldn\'t be built. Check your connection and try again.'); } finally { btn.disabled = false; btn.textContent = label; }
};
let spots = [];
function tray() {
  const todo = i => !!(tl && spots[i] && (spots[i].why || spots[i].full)); // the ones that need a decision come first
  $('tray').innerHTML = trip.shots.map((s, i) => [s, i]).sort((a, b) => todo(b[1]) - todo(a[1])).map(([s, i]) => { const p = pics.get(s.id), o = spots[i]; if (!p) return ''; const txt = !tl ? 'Waiting for your route' : !o ? '' : o.why || (o.full ? `${tl.stops[o.stop].name} already has ${MAX} photos` : o.leg !== undefined ? `${tl.stops[o.leg].name} to ${tl.stops[o.leg + 1].name}, ${Engine.dist(tl, o.into)} in` : `At ${tl.stops[o.stop].name}`), ask = tl && o && (o.why || o.full);
    return `<li data-i="${i}"><img src="${p.url}" alt=""><span>${esc(txt)}${ask ? `<select id="put${i}" aria-label="Choose a place for this photo"><option value="">Choose a place</option>${trip.stops.map((q, k) => placed(q) && !isVia(k) ? `<option value="${k}">${esc(q.name)}</option>` : '').join('')}</select>` : ''}</span><button aria-label="Remove this photo">×</button></li>`; }).join(''); }
$('trip-add').onclick = () => pickInto('tripfiles', Math.max(0, 30 - trip.shots.length));
$('tripfiles').onchange = async e => { const all = [...e.target.files], fs = all.slice(0, Math.max(0, 30 - trip.shots.length)); e.target.value = ''; if (!all.length) return; let bad = 0, n = 0; const btn = $('trip-add'), fresh = [];
  btn.disabled = true; btn.textContent = `Reading 0 of ${fs.length}`; const got = [];
  await each(fs, 3, async (f, i) => { try { const [at, c] = await Promise.all([gps(f).catch(() => null), picture(f)]), id = crypto.randomUUID?.() || Date.now() + '-' + Math.random(), b = await new Promise(y => c.toBlob(y, 'image/jpeg', .9)); if (!b) throw Error('encode'); hold(id, b, c); idb('readwrite', o => o.put(b, id)); got[i] = { id, ...at }; } catch { bad++; } btn.textContent = `Reading ${++n} of ${fs.length}`; });
  fresh.push(...got.filter(Boolean));
  btn.disabled = false; btn.textContent = 'Add trip photos'; if (fresh.length) { trip.shots.push(...fresh); trip.sample = false; list(); }
  await changed(); const no = fresh.filter(s => !placed(s)).length; note(bad ? `${bad} ${bad === 1 ? 'picture' : 'pictures'} couldn't be opened` : all.length > fs.length ? 'A trip holds up to 30 of these photos' : spots.some(o => o.why || o.full) ? 'Some photos need a place. See the list.' : `${fresh.length} ${fresh.length === 1 ? 'photo' : 'photos'} added`);
  const ids = new Set(fresh.map(s => s.id)), hit = tl?.legs.flatMap(l => l.shots).find(s => ids.has(s.id)); if (hit) { pause(); now = hit.T + tl.SH * .5; play.used = 1; paint(); } };
$('tray').addEventListener('change', e => { const i = +e.target.closest('li').dataset.i, s = trip.stops[+e.target.value]; if (e.target.value === '') return; if ((s.photos?.length || 0) >= MAX) return note(`${s.name} already has ${MAX} photos`); s.photos = [...(s.photos || []), trip.shots[i].id]; trip.shots.splice(i, 1); list(); changed(); });
$('tray').addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; const old = structuredClone(trip); trip.shots.splice(+b.closest('li').dataset.i, 1); toast('Photo removed', old); changed(); });

/* ---------- places ---------- */
function parse(t) {
  t = t.trim(); let u = t; try { u = decodeURIComponent(t); } catch {}
  if (/^(https?:\/\/)?(maps\.app\.goo\.gl|goo\.gl)/i.test(t)) return { err: 'Short links can\'t be opened here. Open it in Google Maps and paste the long link, or type the place name.' };
  const m = u.match(/!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)/) || u.match(/[?&](?:q|query|ll|destination)=(-?\d+\.?\d*),\s*(-?\d+\.?\d*)/) || u.match(/@(-?\d+\.\d+),(-?\d+\.\d+)/) || u.match(/^(-?\d+\.\d+)[,\s]+(-?\d+\.\d+)$/);
  if (m) { const lat = +m[1], lng = +m[2]; if (Math.abs(lat) > 84 || Math.abs(lng) > 180) return { err: 'Those coordinates are off the map.' }; const n = u.match(/\/place\/([^/@]+)/); return { name: n ? n[1].replace(/\+/g, ' ').split(',')[0] : 'My place', area: '', cc: '', country: '', lat, lng, pin: true }; }
  return /^https?:/i.test(t) ? { err: 'No position found in this link. Type the place name instead.' } : null;
}
let sug = null, timer, qn = 0;
const closeSug = () => { sug?.el.remove(); if (sug) { sug.inp.setAttribute('aria-expanded', 'false'); sug.inp.removeAttribute('aria-activedescendant'); } sug = null; };
const mark = n => { sug.at = (n + sug.r.length) % sug.r.length; [...sug.el.children].forEach((c, i) => c.setAttribute('aria-selected', i === sug.at)); sug.inp.setAttribute('aria-activedescendant', sug.el.children[sug.at].id); };
// Addresses come from Apple Maps through the iPhone app, so they are asked for only after a pause in typing,
// and only when the text looks like more than a town name (it has a number or 3+ words) or no town matched.
const sleep = ms => new Promise(r => setTimeout(r, ms));
const looksLikeAddress = q => /\d/.test(q) || q.split(/\s+/).length > 2;
async function suggest(inp, i) {
  const q = inp.value.trim(), n = ++qn; if (q.length < 2) return closeSug();
  let towns; try { towns = await ask({ q }); } catch { towns = null; } if (n !== qn || document.activeElement !== inp) return;
  const show = r => { closeSug(); trip.stops[i].err = undefined; hints();
    const el = document.createElement('ul'); el.className = 'sug'; el.id = 'g' + i; el.setAttribute('role', 'listbox'); r.forEach((p, k) => { const li = document.createElement('li'); li.id = `g${i}-${k}`; li.setAttribute('role', 'option'); li.append(p.name); const s = document.createElement('span'); s.textContent = '  ' + where(p); li.append(s); li.onpointerdown = e => { e.preventDefault(); choose(i, p); }; el.append(li); });
    inp.after(el); inp.setAttribute('aria-expanded', 'true'); sug = { el, r, inp, i, at: 0 }; mark(0); };
  const wantAddr = window.nativePlaces && q.length >= 4 && (looksLikeAddress(q) || !towns?.length);
  if (towns?.length && !looksLikeAddress(q)) show(towns); else closeSug();
  if (!wantAddr) { if (!towns) { trip.stops[i].err = 'The place list didn\'t load. Check your connection and type again.'; return hints(); } if (!towns.length) { trip.stops[i].err = 'No match. Try a nearby town, or paste a Google Maps link.'; return hints(); } return; }
  await sleep(350); if (n !== qn || document.activeElement !== inp) return;
  let addr = []; try { addr = (await window.nativePlaces(q)) || []; } catch {} if (n !== qn || document.activeElement !== inp) return;
  addr = addr.filter(p => Number.isFinite(p.lat) && Number.isFinite(p.lng)).map(p => ({ ...p, pin: true }));
  const r = looksLikeAddress(q) ? [...addr, ...(towns || [])] : [...(towns || []), ...addr];
  if (r.length) return show(r.slice(0, 8));
  closeSug(); trip.stops[i].err = 'No match. Check the address, or try a nearby town or a Google Maps link.'; hints();
}
function choose(i, p) { closeSug(); qn++; trip.stops[i] = { ...p, via: trip.stops[i].via, photos: trip.stops[i].photos }; trip.sample = false; list(); changed(); if (p.poi) landmark(trip.stops[i]); const next = trip.stops.findIndex((s, k) => k > i && !placed(s)); if (next > 0) $('s' + next).focus(); else $('s' + i)?.blur(); }
// A famous place picked from Apple Maps gets the photo from its Wikipedia article, with the credit shown on the print.
// Skipped when the place already has photos of yours; remove it like any other photo.
async function landmark(s) {
  if (!window.nativeLandmark || s.photos?.length) return;
  let r; try { r = await window.nativeLandmark(s); } catch { return; } s = r?.data && current(s); if (!s || s.photos?.length) return;
  try { const c = await picture(await (await fetch('data:image/jpeg;base64,' + r.data)).blob()), id = crypto.randomUUID?.() || Date.now() + '-' + Math.random(), b = await new Promise(y => c.toBlob(y, 'image/jpeg', .9)); if (!b) return;
    trip.credits = { ...trip.credits, [id]: r.credit }; hold(id, b, c); idb('readwrite', o => o.put(b, id)); s.photos = [id]; list(); changed(); note(`Added a photo of ${s.name} from Wikipedia. Remove it if you like.`); } catch {}
}
// A street-level picture of a place from Apple Look Around, added to its photos when asked. Look Around covers
// only some cities; the answer says why nothing was added.
async function streetView(s) {
  if (!window.nativeLookAround) return 'Street view needs the iPhone app.'; if ((s.photos?.length || 0) >= MAX) return `${s.name} already has ${MAX} photos.`;
  let r; try { r = await window.nativeLookAround(s); } catch { return 'Street view didn\'t load. Check your connection.'; } if (!r?.data) return `There is no street view at ${s.name}.`; s = current(s); if (!s || (s.photos?.length || 0) >= MAX) return '';
  const c = await picture(await (await fetch('data:image/jpeg;base64,' + r.data)).blob()), id = crypto.randomUUID?.() || Date.now() + '-' + Math.random(), b = await new Promise(y => c.toBlob(y, 'image/jpeg', .9)); if (!b) return 'Street view didn\'t load.';
  trip.credits = { ...trip.credits, [id]: r.credit }; hold(id, b, c); await idb('readwrite', o => o.put(b, id)); s.photos = [...(s.photos || []), id]; list(); changed(); return '';
}
const L = $('list');
L.addEventListener('input', e => { const b = e.target.closest('.stop'); if (!b || e.target.closest('.when')) return; const i = +b.dataset.i, s = trip.stops[i], v = e.target.value;
  if (e.target.dataset.rename) { s.name = v; return changed(); }
  const p = parse(v); if (p && !p.err) { choose(i, p); if (p.name === 'My place') rename(i); return; }
  trip.stops[i] = { name: v, via: s.via, photos: s.photos, err: p?.err }; hints(); drop(); clearTimeout(timer); if (!p) timer = setTimeout(() => suggest(e.target, i), 130); });
L.addEventListener('keydown', e => { if (e.target.closest('.when')) return; if (!sug) { if (e.key === 'Enter' && e.target.dataset.rename) e.target.blur(); return; } const k = { ArrowDown: 1, ArrowUp: -1 }[e.key]; if (k) { e.preventDefault(); mark(sug.at + k); } else if (e.key === 'Enter' || e.key === 'Tab') { if (e.key === 'Enter') e.preventDefault(); choose(sug.i, sug.r[sug.at]); } else if (e.key === 'Escape') closeSug(); });
L.addEventListener('focusin', e => { if (e.target.matches('.in > input') && !e.target.dataset.rename) e.target.select(); });
L.addEventListener('focusout', async e => { if (!e.target.matches('.in > input')) return; if (e.target.dataset.rename) { const s = trip.stops[+e.target.closest('.stop').dataset.i]; if (!s.name.trim()) { s.name = e.target.dataset.rename; changed(); } delete e.target.dataset.rename; return list(); }
  const i = +e.target.closest('.stop').dataset.i, s = trip.stops[i]; clearTimeout(timer); const top = sug?.i === i && sug.r[0]; closeSug();
  if (!placed(s) && s.name.trim() && !s.err) { const p = top || (await ask({ q: s.name }).catch(() => []))[0]; if (trip.stops[i] === s && p && p.name.toLowerCase().startsWith(s.name.split(',')[0].trim().toLowerCase())) { trip.stops[i] = { ...p, via: s.via, photos: s.photos }; trip.sample = false; const inp = $('s' + i); if (inp) inp.value = p.name; changed(); } } });
L.addEventListener('change', e => { if (!e.target.matches('.when input')) return; const s = trip.stops[+e.target.dataset.i], v = e.target.value; if (!s) return;
  if (v) { const [y, m, d] = v.split('-').map(Number); s.at = Date.UTC(y, m - 1, d, 12); s.atSet = true; } else { delete s.at; delete s.atSet; } trip.sample = false; changed(); });
let capT; L.addEventListener('input', e => { if (!e.target.matches('.cap')) return; const k = e.target.dataset.k, v = e.target.value.trim(); trip.captions = { ...trip.captions }; if (v) trip.captions[k] = v; else delete trip.captions[k]; trip.sample = false; clearTimeout(capT); capT = setTimeout(() => { changed().then(() => { const n = tl?.stops.findIndex(q => q.pics?.some(p => p.caption === v && v)), p = n >= 0 && tl.ph.find(p => p.type === 'stop' && p.i === n); if (p && !playing) { now = Math.min(p.b - .9, p.a + 1.6); play.used = 1; paint(); } }); }, 350); });
function rename(i) { const e = $('s' + i); e.dataset.rename = trip.stops[i].name; e.focus(); e.select(); }
L.addEventListener('change', e => { if (e.target.name?.[0] !== 'r') return; trip.modes[+e.target.closest('.go').dataset.i] = e.target.value; trip.sample = false; changed(); });
L.addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; const pc = b.closest('.pics'); if (pc) { photoFor = +pc.dataset.i; if (b.dataset.k) { const old = structuredClone(trip), s = trip.stops[photoFor]; s.photos = s.photos.filter(k => k !== b.dataset.k); toast('Photo removed', old); list(); changed(); } else pickInto('files', MAX - (trip.stops[photoFor].photos?.length || 0)); return; }
  const i = +b.closest('.stop').dataset.i, a = b.dataset.a, st = trip.stops, m = trip.modes;
  if (!a) { open = open === i ? -1 : i; list(); $('m' + i).focus(); return; } if (a === 'rename') { open = -1; list(); return rename(i); }
  const old = structuredClone(trip); trip.sample = false;
  if (a === 'via') st[i].via = !st[i].via; if (a === 'up') { [st[i - 1], st[i]] = [st[i], st[i - 1]]; open--; } if (a === 'down') { [st[i + 1], st[i]] = [st[i], st[i + 1]]; open++; }
  if (a === 'insert') { st.splice(i + 1, 0, { name: '' }); m.splice(i, 0, m[Math.min(i, m.length - 1)]); open = -1; } if (a === 'del') { st.splice(i, 1); m.splice(Math.min(i, m.length - 1), 1); open = -1; toast(`${old.stops[i].name || 'Place'} removed`, old); }
  list(); changed(); if (a === 'insert') $('s' + (i + 1)).focus(); });
$('add').onclick = () => { trip.stops.push({ name: '' }); trip.modes.push(trip.modes.at(-1) || 'car'); trip.sample = false; open = -1; list(); changed(); $('s' + (trip.stops.length - 1)).focus(); };
$('clear').onclick = () => { const old = structuredClone(trip); trip = { ...trip, sample: false, built: false, title: '', shots: [], stops: [{ name: '' }, { name: '' }], modes: ['plane'] }; open = -1; now = .5; fields(); list(); changed(); toast('Trip cleared', old); $('s0').focus(); };
let tt; const note = s => { if (s) { toast(s); $('toast').lastElementChild.hidden = true; emit('toast', { text: s, undo: false }); } }; function toast(s, old) { if (old) emit('toast', { text: s, undo: true }); $('toast').lastElementChild.hidden = false; const t = $('toast'); t.firstElementChild.textContent = s; t.hidden = false; clearTimeout(tt); tt = setTimeout(() => t.hidden = true, 7000); t.lastElementChild.onclick = () => { trip = old; t.hidden = true; fields(); list(); changed(); }; }
$('title').oninput = e => { trip.title = e.target.value; changed(); };
$('opts').addEventListener('change', e => { const k = e.target.name; if (k) { trip[k] = e.target.value; changed(); hints(); } });

/* ---------- routes and timeline ---------- */
const cache = new Map();
const tkey = (a, b) => [a.lat, a.lng, b.lat, b.lng].map(x => (+x).toFixed(5)).join(); // a recorded journey belongs to exactly these two pins
// Within a town or a region, the bundled roads (major roads only) are too coarse, so the iPhone app asks Apple Maps for the
// street-by-street route when there is a connection; otherwise, and for longer journeys, the bundled roads are used.
const STREET = { car: 'drive', bus: 'drive', bike: 'drive', scooter: 'drive', cycle: 'walk', walk: 'walk' };
const street = (a, b, mode) => { const how = STREET[mode], d = KM(a.lng, a.lat, b.lng, b.lat); if (!window.nativeRoute || !how || d > (how === 'walk' ? 40 : 150) || d < .05 || navigator.onLine === false) return Promise.resolve(null); return window.nativeRoute({ a, b, how }).then(r => r?.path?.length >= 4 ? { path: r.path, km: r.km || 0, note: '' } : null, () => null); };
const routed = (a, b, mode) => { const tr = trip.tracks?.[tkey(a, b)]; if (tr) return Promise.resolve({ path: tr.path, km: tr.km, hours: tr.h, ...(tr.alt ? { alt: tr.alt, up: tr.up, top: tr.top } : {}) }); const k = [a.lat, a.lng, b.lat, b.lng, mode].join(); if (!cache.has(k)) cache.set(k, street(a, b, mode).then(r => r || ask({ a, b, mode })).catch(e => { cache.delete(k); throw e; })); return cache.get(k); };
const drop = () => { tl = null; $('export').disabled = true; $('sum').textContent = 'Add your places'; tray(); ping(); };
async function changed(first) {
  store(); const v = ++version, st = trip.stops; $('export').disabled = true; if (st.some(s => !placed(s))) { routes = []; drop(); $('sum').textContent = st.filter(placed).length < 2 ? 'Add at least two places' : 'One place still needs a match'; return hints(); }
  const modes = []; trip.modes.forEach((m, i) => modes[i] = isVia(i) ? modes[i - 1] : m);
  let r; try { r = await Promise.all(modes.map((m, i) => routed(st[i], st[i + 1], m))); } catch { if (v !== version) return; routes = []; drop(); $('sum').textContent = 'Route not loaded'; hints(); say('The route data didn\'t load. Check your connection.', () => changed()); return; }
  if (v !== version) return; if (retry) say(''); routes = r; hints();
  const legs = [], stops = [st[0]]; r.forEach((x, i) => { if (isVia(i)) { const l = legs.at(-1), o = Math.round((l.path.at(-2) - x.path[0]) / 360) * 360; l.path = l.path.concat(x.path.map((c, j) => j % 2 ? c : c + o)); l.km += x.km; if (l.alt && x.alt) { l.alt = l.alt.concat(x.alt); l.up += x.up; l.top = Math.max(l.top, x.top); } else delete l.alt; } else legs.push({ mode: modes[i], path: x.path, km: x.km, ...(x.hours ? { hours: x.hours } : {}), ...(x.alt ? { alt: x.alt, up: x.up, top: x.top } : {}) }); if (!isVia(i + 1)) stops.push(st[i + 1]); });
  const seen = stops.map(s => (s.photos || []).length), auto = stops.map(() => []); legs.forEach(l => l.shots = []);
  const put = placeShots(trip.shots, stops, legs); spots = trip.shots.map((s, i) => { const o = put[i], pic = pics.get(s.id); if (!pic) return o; if (o.leg !== undefined) legs[o.leg].shots.push({ id: s.id, lat: s.lat, lng: s.lng, pic }); else if (o.stop !== undefined) { if (seen[o.stop] >= MAX) return { ...o, full: true }; seen[o.stop]++; auto[o.stop].push(pic); } return o; });
  for (const [k, p] of pics) p.caption = trip.captions?.[k] || '';
  const when = stops.map(s => Math.min(...(s.photos || []).map(k => trip.times?.[k]).filter(Boolean), Infinity)); put.forEach((o, i) => { const at = trip.shots[i].at; if (o.stop !== undefined && at && at < when[o.stop]) when[o.stop] = at; }); when.forEach((t, i) => { if (!isFinite(t)) when[i] = 0; });
  stops.forEach((s, i) => { const inp = $('d' + st.indexOf(s)); if (inp && document.activeElement !== inp) { const t = s.at || when[i]; inp.value = t ? ymd(t) : ''; inp.classList.toggle('auto', !s.atSet && !!t); } }); // show the dates worked out from photos
  const plan = { title: trip.title.trim() || 'My trip', map: trip.map, unit: trip.unit, pace: trip.pace, color: trip.color, style: trip.style, shape: trip.shape, reveal: trip.reveal, face: trip.face, kind: trip.kind, stops: stops.map((s, i) => ({ ...s, at: s.at || when[i] || undefined, k: st.indexOf(s), sub: where(s), pics: [...(s.photos || []).map(k => pics.get(k)).filter(Boolean), ...auto[i]] })), legs };
  tl = Engine.build(plan);
  if (trip.len) { // a chosen length: the pace is scaled until the video fits it (the opening and the end card keep their 9 s)
    let speed = 1; for (let n = 0; n < 4 && Math.abs(tl.dur - trip.len) > .25; n++) { speed = Math.max(.3, Math.min(3, speed * Math.max(1, trip.len - 9) / Math.max(1, tl.dur - 9))); tl = Engine.build({ ...plan, speed, len: trip.len }); } }
  tray(); fit();
  if (first) { const p = tl.ph.find(p => p.type === 'leg' && p.i === Math.min(1, legs.length - 1)); now = p.a + (p.b - p.a) * .52; } now = Math.min(now, tl.dur - .01);
  $('sum').innerHTML = `${esc(Engine.dist(tl, tl.km))}<small>${fmt(tl.dur)} video</small>`; $('export').disabled = false; paint(); ping();
}

/* ---------- preview ---------- */
const cv = $('cv'), PW = Math.min(720, Math.round(innerWidth < 860 ? 540 : 640) & ~1); Engine.size(cv, PW);
// the preview follows the video's shape: tall, 4:5, square or wide
let shown = 'tall'; const pw = () => ({ tall: PW, portrait: Math.round(PW * 1.1) & ~1, square: Math.round(PW * 1.2) & ~1, wide: Math.round(PW * 1.6) & ~1 })[shown];
function fit() { const sh = trip.shape || 'tall'; if (sh === shown && cv.width === pw()) return; shown = sh; $('frame').dataset.shape = sh; Engine.size(cv, pw()); }
let asked = false; const paint = () => { if (!asked && !locked) { asked = true; requestAnimationFrame(() => { asked = false; if (tl && !locked && !playing) frame(); }); } };
function frame() { const miss = Engine.draw(cv, tl, now); $('seek').value = now / tl.dur * 1000; $('time').textContent = `${fmt(now)} / ${fmt(tl.dur)}`; tick(); return miss; }
Engine.onload = paint; document.addEventListener('visibilitychange', () => { if (document.hidden && playing) pause(); }); Engine.ready.then(paint).catch(() => say('The map didn\'t load. Check your connection and reload the page.')); document.fonts?.load('700 40px "Barlow Condensed"').then(() => document.fonts.load('500 40px "Barlow Condensed"')).then(paint);
let lastT = 0, warmT = -9;
function run(ts) { if (!playing) return; if (!tl) return pause(); const dt = Math.min(.1, (ts - lastT) / 1000); lastT = ts; if (now - warmT > 1 || now < warmT) { warmT = now; Engine.warm(tl, now, pw()); } now += dt; if (now >= tl.dur) { now = tl.dur - .01; frame(); return pause(); } frame(); requestAnimationFrame(run); }
function play() { if (!tl || locked) return; if (now > tl.dur - .1) now = 0; playing = true; icons(); lastT = performance.now(); Engine.settle(tl, now, pw()).then(() => { lastT = performance.now(); requestAnimationFrame(run); }); }
function pause() { playing = false; icons(); }
const icons = () => { $('ico').setAttribute('d', playing ? 'M6 4h4v16H6zM14 4h4v16h-4z' : 'M7 4v16l13-8z'); $('play').setAttribute('aria-label', playing ? 'Pause' : 'Play'); $('big').setAttribute('aria-label', playing ? 'Pause preview' : 'Play preview'); $('big').firstElementChild.style.opacity = playing ? 0 : .92; tick(true); };
$('play').onclick = $('big').onclick = () => { if (!playing && now > 0 && !play.used) now = 0; play.used = 1; playing ? pause() : play(); };
$('seek').oninput = e => { if (!tl) return; pause(); play.used = 1; now = e.target.value / 1000 * tl.dur; paint(); };

/* ---------- recording a trip from the phone's location ---------- */
// The app keeps the points (also in the background). Stop turns them into places and journeys: where you started and
// finished, plus wherever you stayed a while; each journey follows the recorded line. The sizes follow the recording, so
// a hike, a bike loop or a day in town works like a road trip: a loop or an out-and-back gets its farthest point as a place.
const REC = window.nativeRec;
let recTimer;
async function recShow() { if (!REC) return; let st; try { st = await REC.status(); } catch { return; } const on = !!st?.on;
  $('rec').hidden = false; $('recgo').textContent = on ? 'Stop and make my trip' : 'Record my trip'; $('recgo').classList.toggle('solid', on); $('recgo').classList.toggle('line', !on); $('recdrop').hidden = !on;
  $('recnote').textContent = on ? `Recording since ${new Date(st.since * 1000).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'UTC' })} · ${st.km} km so far. You can lock the phone or use other apps.` : 'Turn this on when you set off, for a road trip, a hike, a bike ride or a day in town. The app follows your route, also in the background, and finds the places where you stayed.';
  clearTimeout(recTimer); if (on) recTimer = setTimeout(recShow, 8000); }
const NO_JOURNEY = 'There isn\'t a journey in this recording yet: it needs a route of at least a few hundred metres.';
// How you travelled, from the speeds between points (km/h): the fast end (90th percentile, by distance) tells a car
// from a bicycle, as a ride rarely goes past 32 km/h while a car on any open road does.
function howFrom(seg, d) {
  let km = 0, h = 0, jump = false; const v = [];
  for (let j = 1; j < seg.length; j++) { const k = d(seg[j - 1], seg[j]), dt = (seg[j].t - seg[j - 1].t) / 3600; if (k > 80) jump = true; if (dt <= 0 || dt > 1 / 6) continue; km += k; h += dt; v.push([k / dt, k]); } // gaps over 10 minutes are pauses
  const all = d(seg[0], seg.at(-1)), hours = Math.max(.02, (seg.at(-1).t - seg[0].t) / 3600);
  if (jump || all / hours > 220) return 'plane';
  if (!v.length || km < .05) return 'walk';
  v.sort((a, b) => a[0] - b[0]); let w = 0, fast = v.at(-1)[0]; for (const [s, k] of v) if ((w += k) >= km * .9) { fast = s; break; }
  const moving = km / Math.max(h, 1e-6);
  return fast < 8.5 ? 'walk' : fast < 32 && moving >= 7 && moving < 26 ? 'cycle' : 'car';
}
// Heights along a journey, from the GPS: gaps filled in, then averaged over about 120 m, as a phone's height wobbles by
// several metres. Null when fewer than half the points have one.
function heights(seg, d) {
  const n = seg.length, a = seg.map(p => p.alt); if (n < 2 || a.filter(x => x != null).length < n / 2) return null;
  let last = -1; for (let i = 0; i < n; i++) if (a[i] != null) { for (let j = last + 1; j < i; j++) a[j] = last < 0 ? a[i] : a[last] + (a[i] - a[last]) * (j - last) / (i - last); last = i; }
  for (let j = last + 1; j < n; j++) a[j] = a[last];
  const run = [0]; for (let i = 1; i < n; i++) run.push(run[i - 1] + d(seg[i - 1], seg[i]));
  const out = []; let lo = 0, hi = 0, sum = 0; for (let i = 0; i < n; i++) { while (hi < n && run[hi] - run[i] <= .06) sum += a[hi++]; while (run[i] - run[lo] > .06) sum -= a[lo++]; out.push(sum / (hi - lo)); }
  return out;
}
// metres climbed, counting a rise only once it is 3 m or more, so the wobble left after smoothing isn't added up
const climbed = h => { let up = 0, ref = h[0]; for (const x of h) { if (x - ref >= 3) { up += x - ref; ref = x; } else if (x < ref) ref = x; } return up; };
// flat is [seconds, lat, lng, ...] (w = 3) or [seconds, lat, lng, altitude, ...] (w = 4, as the app records; -100000 is unknown).
// kind is what was chosen when the recording started: 'road' (or nothing) guesses how you travelled from your speed;
// 'hike' and 'bike' make every journey on foot or by bicycle, with a hike's or a ride's smaller places however far you go.
async function fromTrack(flat, w = 3, kind = '') {
  const P = []; for (let i = 0; i + w - 1 < flat.length; i += w) P.push({ t: flat[i], lat: flat[i + 1], lng: flat[i + 2], alt: w > 3 && flat[i + 3] > -1e4 ? flat[i + 3] : null });
  const d = (a, b) => KM(a.lng, a.lat, b.lng, b.lat), kmh = (a, b) => d(a, b) / Math.max(1, b.t - a.t) * 3600;
  // a phone's first fix, or a single bad one, can be hundreds of metres off: drop a point that only an impossibly fast
  // hop reaches (over 150 km/h within two minutes), so it can't turn a ride into a car journey or open a loop
  while (P.length > 2 && P[1].t - P[0].t < 120 && d(P[0], P[1]) > .2 && kmh(P[0], P[1]) > 150) P.shift();
  for (let i = 1; i + 1 < P.length; i++) { const a = P[i - 1], p = P[i], b = P[i + 1]; if (b.t - a.t < 240 && d(a, p) > .2 && kmh(a, p) > 150 && kmh(p, b) > 150 && d(a, b) < .5 * Math.min(d(a, p), d(p, b))) P.splice(i--, 1); }
  if (P.length < 2) return null; const n = P.length;
  const run = [0]; for (let i = 1; i < n; i++) run.push(run[i - 1] + d(P[i - 1], P[i])); const along = (i, j) => run[j] - run[i];
  let span = 0; for (const p of P) span = Math.max(span, d(P[0], p)); if (run[n - 1] < .3 || span < .15) return null;
  // the scales: a road trip keeps its old ones (a stay of 40 minutes within 3 km, places at least 15 km apart); a hike,
  // a ride or a day in town stops for 20 minutes within 150 m, and its places only need to be a part of the trip apart
  const out = kind === 'hike' || kind === 'bike', big = !out && span > 40, STAY = (big ? 40 : 20) * 60, R = big ? 3 : .15, GAP = Math.min(15, Math.max(.25, span * .15));
  const st = [{ a: 0, b: 0 }];
  for (let i = 0; i < n - 1;) { let j = i; while (j + 1 < n && d(P[i], P[j + 1]) < R) j++;
    if (j > i && P[j].t - P[i].t >= STAY) { // the place is where you spent the longest still; the journeys end and start near it
      let c = i; for (let k = i; k < j; k++) if (P[k + 1].t - P[k].t > P[c + 1].t - P[c].t) c = k; let a = i, b = j; while (a < c && d(P[a], P[c]) >= R / 3) a++; while (b > c && d(P[b], P[c]) >= R / 3) b--;
      st.push({ a, b }); i = j + 1; } else i++; }
  st.push({ a: n - 1, b: n - 1 });
  for (let i = 1; i < st.length; i++) { const x = st[i - 1], y = st[i]; if (y.a <= x.b || (d(P[x.b], P[y.a]) < GAP && along(x.b, y.a) < 3 * GAP && !(st.length === 2 && along(x.b, y.a) >= .3))) { x.b = Math.max(x.b, y.b); st.splice(i--, 1); } } // too close to count as a journey (but a short loop or out-and-back of 300 m or more is kept: see below)
  if (st.length === 2 && d(P[st[0].b], P[st[1].a]) < GAP) { // back where you began: the farthest point becomes a place
    let f = st[0].b; for (let i = st[0].b; i <= st[1].a; i++) if (d(P[st[0].b], P[i]) > d(P[st[0].b], P[f])) f = i;
    if (d(P[st[0].b], P[f]) < .1) return null; st.splice(1, 0, { a: f, b: f }); }
  if (st.length < 2) return null;
  const stops = [], modes = [], tracks = {};
  for (const s of st) { const p = P[s.a], t = await ask({ spot: p }).catch(() => null); stops.push({ ...(t || { name: 'My place', area: '', cc: '', country: '' }), lat: +p.lat.toFixed(5), lng: +p.lng.toFixed(5), at: p.t * 1000, via: false, photos: [] }); }
  for (let i = 1; i < st.length; i++) { const seg = P.slice(st[i - 1].b, st[i].a + 1), k = Math.ceil(seg.length / 1500), path = []; let km = 0;
    const hs = heights(seg, d), alt = [];
    seg.forEach((p, j) => { if (j) km += d(seg[j - 1], p); if (j % k === 0 || j === seg.length - 1) { path.push(p.lng, p.lat); if (hs) alt.push(Math.round(hs[j])); } });
    const h = Math.max(.02, (seg.at(-1).t - seg[0].t) / 3600);
    modes.push(kind === 'hike' ? 'walk' : kind === 'bike' ? 'cycle' : howFrom(seg, d)); tracks[tkey(stops[i - 1], stops[i])] = { path, km: Math.round(km * 100) / 100, h: Math.round(h * 100) / 100, ...(hs ? { alt, up: Math.round(climbed(hs)), top: Math.round(Math.max(...hs)) } : {}) }; }
  const land = [...new Set(stops.map(s => s.country).filter(Boolean))], when = new Date(P[0].t * 1000).toLocaleDateString('en-US', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const what = kind === 'hike' ? 'Hike' : kind === 'bike' ? 'Ride' : big ? '' : { walk: 'Walk', cycle: 'Ride' }[modes.every(m => m === modes[0]) && modes[0]] || '', home = !big && stops[0].name !== 'My place' ? stops[0].name : '';
  return { stops, modes, tracks, ...(out ? { kind } : {}), title: what && home ? `${what} from ${home}, ${when}` : (land.length && land.length < 3 ? land.join(' and ') + ', ' : '') + when };
}
if (REC) {
  $('recgo').onclick = async () => { const st = await REC.status().catch(() => null);
    if (!st?.on) { const ok = await REC.start().catch(() => null); if (!ok) say('Location is off for Travel Vlog. Turn it on in Settings, Travel Vlog, Location, then try again.'); return recShow(); }
    await REC.stop(); recShow(); const t = await fromTrack(await REC.points().catch(() => []), 4, (await REC.status().catch(() => null))?.kind); if (!t) return say(NO_JOURNEY);
    const old = structuredClone(trip); trip = { ...trip, sample: false, built: false, recorded: true, title: t.title.slice(0, 60), stops: t.stops, modes: t.modes, tracks: { ...t.tracks }, shots: [], kind: t.kind }; open = -1; now = .5; say(''); fields(); list(); await changed(); toast(`Trip made from your route: ${t.stops.length} places`, old); };
  $('recdrop').onclick = async () => { await REC.clear().catch(() => {}); recShow(); note('Recording discarded'); };
  document.addEventListener('visibilitychange', () => document.hidden || recShow()); recShow();
}

/* ---------- editing on the map: drag a pin to move a place, tap a journey to change how you travelled ---------- */
const frameEl = $('frame'), ghost = $('ghost'), menu = $('rides');
const toFrame = e => { const r = cv.getBoundingClientRect(); return [(e.clientX - r.left) / r.width * Engine.FW, (e.clientY - r.top) / r.height * Engine.FH]; };
const hitAt = e => tl && !locked && !$('vid') ? Engine.pick(tl, now, ...toFrame(e)) : null;
let drag = null, eat = false;
frameEl.addEventListener('touchstart', e => { if (e.touches.length === 1 && hitAt(e.touches[0])?.type === 'stop') e.preventDefault(); }, { passive: false }); // keep the page still while a pin is dragged
frameEl.addEventListener('pointerdown', e => { eat = false; if (e.target.closest('#rides')) return; menu.hidden = true; const h = hitAt(e); if (!h) return; e.preventDefault(); pause(); eat = true; drag = { h, x: e.clientX, y: e.clientY, moved: false }; frameEl.setPointerCapture(e.pointerId); });
frameEl.addEventListener('pointermove', e => { if (!drag || drag.h.type !== 'stop') return; if (Math.hypot(e.clientX - drag.x, e.clientY - drag.y) > 8) drag.moved = true; if (!drag.moved) return; const r = frameEl.getBoundingClientRect(); ghost.hidden = false; ghost.style.left = e.clientX - r.left + 'px'; ghost.style.top = e.clientY - r.top + 'px'; ghost.lastElementChild.textContent = tl.stops[drag.h.i].name; });
frameEl.addEventListener('pointerup', e => { const d = drag; drag = null; ghost.hidden = true; if (!d) return;
  if (d.h.type === 'stop' && d.moved) return moveStop(tl.stops[d.h.i].k, Engine.unproject(tl, now, ...toFrame(e)));
  if (d.h.type === 'leg') { const r = frameEl.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top, a = tl.stops[d.h.i].k, mode = trip.modes[a];
    menu.innerHTML = `<p>${esc(tl.stops[d.h.i].name)} → ${esc(tl.stops[d.h.i + 1].name)}</p><div>${Object.entries(RIDES).map(([k, [t, p]]) => `<button data-m="${k}" aria-label="${t}" aria-pressed="${k === mode}"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="${p}"/></svg></button>`).join('')}</div>`;
    menu.dataset.a = a; menu.dataset.b = tl.stops[d.h.i + 1].k; menu.hidden = false; menu.style.left = Math.max(8, Math.min(r.width - menu.offsetWidth - 8, x - menu.offsetWidth / 2)) + 'px'; menu.style.top = Math.max(8, Math.min(r.height - menu.offsetHeight - 8, y + 18)) + 'px'; } });
frameEl.addEventListener('pointercancel', () => { drag = null; ghost.hidden = true; });
frameEl.addEventListener('click', e => { if (eat && !e.target.closest('#rides')) { eat = false; e.stopPropagation(); e.preventDefault(); } }, true); // a tap on a pin or a line doesn't also play or pause
menu.addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; const old = structuredClone(trip); for (let i = +menu.dataset.a; i < +menu.dataset.b; i++) trip.modes[i] = b.dataset.m; trip.sample = false; menu.hidden = true; list(); changed(); toast(`Now ${RIDES[b.dataset.m][0].toLowerCase()}`, old); });
async function moveStop(k, ll) {
  const s = trip.stops[k], old = structuredClone(trip); if (!s || !Number.isFinite(ll.lat)) return;
  let next = { ...s, lat: ll.lat, lng: ll.lng };
  if (KM(s.lng, s.lat, ll.lng, ll.lat) > 5) { const p = await ask({ spot: ll }).catch(() => null); next = { ...(p || { name: 'My place', area: '', cc: '', country: '' }), lat: ll.lat, lng: ll.lng, via: s.via, photos: (s.photos || []).filter(k => !trip.credits?.[k]) }; } // a Wikipedia photo belongs to the old place; yours stay
  trip.stops[k] = next; trip.sample = false; list(); changed(); toast(next.name === s.name ? `Moved ${s.name}` : `Moved ${s.name} to ${next.name}`, old);
}

/* ---------- export ---------- */
let retry = false;
function say(s, again) { emit('message', { text: s || '', retry: !!again }); const m = $('msg'); m.textContent = s; m.hidden = !s; retry = !!again; if (again) { const b = document.createElement('button'); b.className = 'line'; b.textContent = 'Try again'; b.onclick = () => { say(''); again(); }; m.append(' ', b); } }
let stop = false, file = null, url = null, FPS = 30, want = { res: 1080, fps: 30 };
// H.264 High, Main and Baseline, at the level the size and frame rate need (4.0 is 1080p at 30 fps, 5.2 is 4K at 60 fps)
const level = (w, h, fps) => { const mb = Math.ceil(w / 16) * Math.ceil(h / 16), r = mb * fps; return mb <= 8192 && r <= 245760 ? '28' : mb <= 8704 && r <= 522240 ? '2a' : mb <= 22080 && r <= 589824 ? '32' : mb <= 36864 && r <= 983040 ? '33' : '34'; };
const codecs = (w, h, fps) => { const l = level(w, h, fps); return [`avc1.6400${l}`, `avc1.4d00${l}`, `avc1.42e0${l}`]; };
// Every setting this device says it supports, best first. "Supported" is not a promise: an encoder can accept
// frames and then never answer (the iOS Simulator does this with the High profile), so make() moves on when one stalls.
// The chosen size first (1080p, 1440p or 4K, by the short side), then the smaller ones, so a phone that can't make
// the bigger video still makes one. The bit rate follows the number of pixels a second.
async function picks() { const ok = []; if (!window.VideoEncoder) return ok; const [W, H] = { tall: [1080, 1920], portrait: [1080, 1350], square: [1080, 1080], wide: [1920, 1080] }[trip.shape || 'tall'];
  for (const res of [2160, 1440, 1080, 720].filter(r => r <= want.res)) for (const fps of [...new Set([want.fps, 30])]) { const k = res / 1080, w = Math.round(W * k / 2) * 2, h = Math.round(H * k / 2) * 2, bitrate = Math.min(50e6, Math.round(w * h * fps * .18));
    for (const codec of codecs(w, h, fps)) { const c = { codec, width: w, height: h, bitrate, framerate: fps, avc: { format: 'avc' } }; try { if ((await VideoEncoder.isConfigSupported(c)).supported) ok.push(c); } catch {} } }
  return ok; }
const CODEC = 'travel-map-video:codec'; // the encoder setting that last worked here, tried first next time
const STALL = 6000; // ms an encoder may sit on a full queue, or on flush, before we try the next setting
async function make() {
  if (!tl || locked) return; pause(); say(''); locked = true; stop = false; const T = tl; let lock, enc; const relock = () => { if (locked && !file && document.visibilityState === 'visible') navigator.wakeLock?.request('screen').then(l => lock = l).catch(() => {}); }; document.addEventListener('visibilitychange', relock);
  $('busy').hidden = false; $('big').hidden = true; $('bar').hidden = true; $('export').disabled = true; $('form').inert = true; $('pct').textContent = '0%'; $('prog').style.setProperty('--p', '0%'); $('show').scrollIntoView({ block: 'start' }); emit('progress', { p: 0, stage: 'Getting ready' });
  try { lock = await navigator.wakeLock?.request('screen'); } catch {}
  try {
    const confs = await picks(); if (!confs.length) throw Error('codec');
    // Each setting that stalls costs 6 s, so the one that worked last time goes first (the largest size still wins).
    let known = null; try { known = localStorage.getItem(CODEC); } catch {} const prof = c => c.codec.slice(5, 7); confs.sort((a, b) => b.width * b.height - a.width * a.height || b.framerate - a.framerate || (prof(b) === known) - (prof(a) === known));
    await Promise.race([Promise.all([500, 600, 700].map(w => document.fonts.load(`${w} 40px "Barlow Condensed"`))), new Promise(r => setTimeout(r, 4000))]).catch(() => {});
    let conf;
    for (const c of confs) {
      try { file = await draw(T, c, e => enc = e); conf = c; break; }
      catch (e) { if (e.message !== 'stall') throw e; console.warn('encoder stalled, trying the next setting', c); try { if (enc.state !== 'closed') enc.close(); } catch {} $('pct').textContent = '0%'; $('prog').style.setProperty('--p', '0%'); emit('progress', { p: 0, stage: 'Trying another video setting' }); }
    }
    if (!conf) throw Error('codec');
    try { localStorage.setItem(CODEC, conf.codec.slice(5, 7)); } catch {} // the profile (High, Main or Baseline) that worked
    finish(T);
    const short = Math.min(conf.width, conf.height); if (short < want.res || conf.framerate < want.fps) say(`This iPhone made it at ${conf.width} × ${conf.height}, ${conf.framerate} frames per second: the larger setting isn't supported here.`);
  } catch (e) {
    if (e.message !== 'stopped') { console.error(e); say(e.message === 'codec' ? 'This iPhone can\'t make the video. Update to the latest iOS and try again.' : e.message === 'lost' ? 'The phone paused the drawing. Keep this page open and on screen, then try again.' : e.message === 'map' ? 'Part of the map didn\'t load. Check your connection and try again.' : 'The video stopped before it was finished. Close other apps or tabs and try again.'); }
    back();
  } finally { window.nativeTilesWarm?.([]); document.removeEventListener('visibilitychange', relock); try { if (enc && enc.state !== 'closed') enc.close(); } catch {} lock?.release?.().catch(() => {}); $('busy').hidden = true; $('stage').textContent = 'Drawing your video. Keep this screen open.'; }
}
// Draws and encodes the whole video with one encoder setting. Throws Error('stall') when the encoder stops answering.
async function draw(T, conf, keep) {
  let fail = null;
  const out = []; let size = 0; // pieces of the finished file; no second full copy in memory
  const onData = (d, pos) => { if (pos === size) { out.push(d.slice()); size += d.length; return; } let at = 0; for (const c of out) { const a = Math.max(pos, at), b = Math.min(pos + d.length, at + c.length); if (a < b) c.set(d.subarray(a - pos, b - pos), a - at); at += c.length; } if (pos + d.length > size) { out.push(d.slice(size - pos)); size = pos + d.length; } };
  FPS = conf.framerate;
  const mux = new Mp4Muxer.Muxer({ target: new Mp4Muxer.StreamTarget({ onData }), video: { codec: 'avc', width: conf.width, height: conf.height, frameRate: FPS }, fastStart: 'in-memory' });
  const enc = new VideoEncoder({ output: (c, m) => mux.addVideoChunk(c, m), error: e => fail = e }); keep(enc); enc.configure(conf); Engine.size(cv, conf.width);
  window.nativeTilesWarm?.(Engine.plan(T, conf.width), Engine.kind); // close-up map tiles are fetched ahead, while the first frames are drawn
  const N = Math.round(T.dur * FPS), t0 = performance.now();
  for (let i = 0; i < N; i++) {
    if (stop) throw Error('stopped'); if (fail) throw fail; const t = i / FPS;
    if (!await Engine.settle(T, t, conf.width, () => stop)) { if (stop) throw Error('stopped'); throw Error(Engine.lost ? 'lost' : 'map'); }
    if (i % 30 === 0) Engine.warm(T, t + 1, conf.width, 2); Engine.draw(cv, T, t);
    const f = new VideoFrame(cv, { timestamp: Math.round(i * 1e6 / FPS), duration: Math.round(1e6 / FPS) }); enc.encode(f, { keyFrame: i % (FPS * 2) === 0 }); f.close();
    const w0 = performance.now(); while (enc.encodeQueueSize > 3 && !fail) { if (stop) throw Error('stopped'); if (performance.now() - w0 > STALL) throw Error('stall'); await new Promise(r => setTimeout(r, 4)); }
    if (i % 6 === 0) { const p = i / N * 100, left = (performance.now() - t0) / (i + 1) * (N - i) / 1000; $('pct').textContent = Math.floor(p) + '%'; $('prog').style.setProperty('--p', p + '%'); if (i > 60) $('stage').textContent = `${left > 75 ? 'About ' + Math.ceil(left / 60) + ' min' : 'Less than ' + Math.max(10, Math.ceil(left / 10) * 10) + ' s'} left. Keep this screen open.`; emit('progress', { p, stage: i > 60 ? $('stage').textContent : 'Drawing your video. Keep this screen open.' }); await new Promise(r => setTimeout(r)); }
  }
  let timer; await Promise.race([enc.flush(), new Promise((_, n) => timer = setTimeout(() => n(Error('stall')), STALL))]).finally(() => clearTimeout(timer));
  if (fail) throw fail; mux.finalize(); return new Blob(out, { type: 'video/mp4' });
}
function finish(T) { cv.hidden = true; url = URL.createObjectURL(file); const v = document.createElement('video'); Object.assign(v, { src: url, controls: true, playsInline: true, loop: true, muted: true, id: 'vid' }); $('frame').prepend(v); v.play().catch(() => {}); $('done').hidden = false; $('make').hidden = true; $('form').inert = false; $('save').focus({ preventScroll: true }); }
function back() { locked = false; $('vid')?.remove(); if (url) URL.revokeObjectURL(url); url = file = null; cv.hidden = false; Engine.size(cv, pw()); $('done').hidden = true; $('make').hidden = $('big').hidden = $('bar').hidden = false; $('form').inert = false; $('export').disabled = !tl; icons(); paint(); }
// the written half of the result: journeys with distances, ready to paste as a caption
const summary = T => [T.title, '', ...T.legs.map((l, i) => `${i + 1}. ${T.stops[i].name} to ${T.stops[i + 1].name}, ${RIDES[l.mode][0].toLowerCase()}, ${Engine.dist(T, l.kmTotal)}`), '', `Total: ${Engine.dist(T, T.km)}`].join('\n');
$('copy').onclick = () => tl && navigator.clipboard.writeText(summary(tl)).then(() => say('Journey list copied.'), () => say(summary(tl)));
$('export').onclick = make; $('cancel').onclick = () => stop = true; $('edit').onclick = () => { say(''); back(); };
$('form').addEventListener('input', () => file && (say(''), back()), true); $('form').addEventListener('click', e => file && e.target.closest('button,label') && (say(''), back()), true);
let dl; const dlReady = (window.claude?.use ? window.claude.use('downloads') : Promise.resolve(null)).then(d => dl = d).catch(() => null);
$('share').hidden = !window.nativeShare;
$('share').onclick = async () => { const name = (trip.title.trim() || 'My trip').replace(/[^\p{L}\p{N} _-]/gu, '').trim().replace(/\s+/g, '-') || 'My-trip';
  try { await window.nativeShare({ filename: name + '.mp4', data: file }); say('Shared.'); } catch (e) { if (!/cancelled/.test(e?.message || '')) say('The video couldn\'t be shared. Try Save to Photos, then share it from Photos.'); } };
$('save').onclick = async () => {
  const name = (trip.title.trim() || 'My trip').replace(/[^\p{L}\p{N} _-]/gu, '').trim().replace(/\s+/g, '-') || 'My-trip', d = dl || await Promise.race([dlReady, new Promise(r => setTimeout(r, 8000))]);
  if (!d) return say('Saving isn\'t available in this view. Open this page from your own Claude account in a browser and make the video there.');
  try { await d.save({ filename: name + '.mp4', data: file }); say('Saved to Photos. Add your music in Instagram or your editor.'); }
  catch (e) { say(e?.code === 'declined' ? 'Not saved. In Settings, allow Travel Vlog to add photos, then try again.' : e?.code === 'rate_limited' ? 'A save is already open. Wait a moment, then try again.' : e?.code === 'too_large' ? 'The file is too large for this app. Choose the Quick pace and make it again.' : e?.code === 'host_unavailable' ? 'This app can\'t save files. Open the page in a browser to save the video.' : 'The video could not be saved here. Try opening the page in a browser.'); }
};
/* ---------- the iPhone app's API: SwiftUI calls these with callAsyncJavaScript; every call returns JSON ---------- */
const shotText = i => { const o = spots[i]; return !tl ? 'Waiting for your route' : !o ? '' : o.why || (o.full ? `${tl.stops[o.stop].name} already has ${MAX} photos` : o.leg !== undefined ? `${tl.stops[o.leg].name} to ${tl.stops[o.leg + 1].name}, ${Engine.dist(tl, o.into)} in` : `At ${tl.stops[o.stop].name}`); };
function state() {
  return { ready: !!tl, sum: tl ? '' : $('sum').textContent, dur: tl?.dur || 0, km: tl ? Engine.dist(tl, tl.km) : '', busy: locked,
    legs: trip.modes.map((m, i) => ({ km: routes[i] ? Engine.dist({ unit: trip.unit }, routes[i].km) : '', note: routes[i]?.note || '' })),
    stops: trip.stops.map((s, i) => ({ placed: placed(s), sub: placed(s) ? where(s) : '', err: !placed(s) && s.name ? s.err || 'Pick a match from the list, or paste a Google Maps link.' : '', date: $('d' + i)?.value || '', auto: !!$('d' + i)?.classList.contains('auto') })),
    shots: trip.shots.map((s, i) => ({ id: s.id, text: shotText(i), needs: !!(tl && spots[i] && (spots[i].why || spots[i].full)) })) };
}
// Passes the progress text a button shows (Reading 3 of 40…) on to the app while a job runs.
async function watch(el, job) { const mo = el && new MutationObserver(() => emit('busy', { text: el.textContent })); mo?.observe(el, { childList: true, characterData: true, subtree: true }); try { return await job(); } finally { mo?.disconnect(); emit('busy', { text: '' }); } }
const said = () => $('msg').hidden ? '' : $('msg').firstChild?.textContent || '';
const legacyText = (() => { try { return localStorage.getItem(KEY); } catch { return null; } })(); // the web-only editor's trip, read before the app shows any trip
window.TV = {
  version: 1,
  async load(doc, tk) { if (!valid(doc)) throw Error('This trip could not be opened.'); if (file) back(); pause(); closeSug(); say(''); token = String(tk || ''); trip = clean(doc); sent = JSON.stringify(trip); open = -1; now = .5; fields(); list(); await loadPhotos(); await changed(true); return state(); },
  async update(doc) { if (!valid(doc)) throw Error('This trip could not be opened.'); if (file) back(); closeSug(); trip = clean(doc); sent = JSON.stringify(trip); fields(); list(); await loadPhotos(); await changed(); return state(); },
  state,
  async search(q) { q = String(q || '').trim(); const p = parse(q); if (p) { if (p.err) throw Error(p.err); return [{ ...p, sub: '' }]; } if (q.length < 2) return [];
    let towns = []; try { towns = await ask({ q }) || []; } catch {}
    let addr = []; if (window.nativePlaces && q.length >= 4 && (looksLikeAddress(q) || !towns.length)) try { addr = ((await window.nativePlaces(q)) || []).filter(p => Number.isFinite(p.lat) && Number.isFinite(p.lng)).map(p => ({ ...p, pin: true })); } catch {}
    return (looksLikeAddress(q) ? [...addr, ...towns] : [...towns, ...addr]).slice(0, 8).map(p => ({ name: p.name, area: p.area || '', cc: p.cc || '', country: p.country || '', lat: p.lat, lng: p.lng, poi: !!p.poi, sub: where(p) })); },
  async landmark(i) { const s = trip.stops[i]; if (s && placed(s)) await landmark(s); return null; },
  async streetView(i) { const s = trip.stops[i]; if (!s || !placed(s)) throw Error('Choose this place first.'); const why = await streetView(s); if (why) throw Error(why); return state(); },
  thumbs(ids) { const o = {}; for (const id of ids || []) { const p = pics.get(id); if (p) o[id] = p.url; } return o; },
  async addStopPhotos(i) { const s = trip.stops[i]; if (!s || !placed(s)) throw Error('Choose this place first.'); photoFor = i; await watch($('f' + i), () => pickInto('files', MAX - (s.photos?.length || 0))); return state(); },
  async addTripPhotos() { await watch($('trip-add'), () => pickInto('tripfiles', Math.max(0, 30 - trip.shots.length))); return state(); },
  async buildFromPhotos() { say(''); const before = trip; await watch($('build'), () => pickInto('buildfiles', 400)); return { built: trip !== before && trip.built, message: said() }; },
  async fromRecording() { say(''); const t = await fromTrack(await window.nativeRec.points().catch(() => []), 4, (await window.nativeRec.status().catch(() => null))?.kind); if (!t) return { built: false, message: NO_JOURNEY };
    trip = { ...trip, sample: false, built: false, recorded: true, title: t.title.slice(0, 60), stops: t.stops, modes: t.modes, tracks: { ...t.tracks }, shots: [], kind: t.kind }; open = -1; now = .5; fields(); list(); await changed(); return { built: true, message: '' }; },
  playPreview() { if (!tl || locked) return false; if (!playing && now > 0 && !play.used) now = 0; play.used = 1; play(); return true; },
  pausePreview() { pause(); return true; },
  seek(t) { if (!tl) return false; pause(); play.used = 1; now = Math.max(0, Math.min(tl.dur - .01, +t || 0)); paint(); tick(true); return true; },
  async makeVideo(o) { if (!tl) throw Error('Add at least two places first.'); want = { res: [1080, 1440, 2160].includes(o?.res) ? o.res : 1080, fps: o?.fps === 60 ? 60 : 30 }; await make(); return { ok: !!file, message: said() }; },
  cancel() { stop = true; return true; },
  async save() { if (!file) throw Error('Make the video first.'); await $('save').onclick(); return said(); },
  async share() { if (!file) throw Error('Make the video first.'); await $('share').onclick(); return said(); },
  discardVideo() { if (file || locked) { say(''); back(); } return true; },
  avatar(url) { Engine.avatar(typeof url === 'string' && url.startsWith('data:image/') ? url : null); return true; }, // the traveller's photo over the vehicle, or null for none
  journeyList() { return tl ? summary(tl) : ''; },
  undo() { const b = $('toast').lastElementChild; if (!$('toast').hidden && !b.hidden) b.click(); return true; },
  async purge(keep) { if (locked) return 0; try { localStorage.removeItem(KEY); } catch {} const k = new Set([...(keep || []), ...trip.stops.flatMap(s => s.photos || []), ...trip.shots.map(s => s.id)]); const keys = await idb('readonly', o => o.getAllKeys()); let n = 0; for (const id of keys || []) if (!k.has(id)) { forget(id); pics.delete(id); n++; }
    for (const id of await idb('readonly', o => o.getAllKeys(), 'thumbs') || []) if (!k.has(id)) idb('readwrite', o => o.delete(id), 'thumbs'); return n; },
  legacy() { try { const t = JSON.parse(legacyText); return valid(t) && !t.sample ? clean(t) : null; } catch { return null; } }
};
window.TVTest = { options, placeShots, plan, fromTrack }; // for tests/web_placement_test.py
if (hot?.ready) hot.ready(boot); else boot(hot?.data);
emit('ready', { version: window.TV.version });
}
