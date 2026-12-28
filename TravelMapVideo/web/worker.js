// Place search and route finding. Runs off the main thread so typing and playback stay smooth.
const load = async (f, tries = 3) => { // short retries cover a flaky phone connection
  for (let i = 1; ; i++) try { const r = await fetch('data/' + f); if (!r.ok) throw Error(f + ' ' + r.status); return await r.json(); }
  catch (e) { if (i >= tries) throw e; await new Promise(r => setTimeout(r, 400 * i)); }
};
// remember a result, but never remember a failure
const once = make => { let p; return () => p ||= make().catch(e => { p = null; throw e; }); };
const RAD = Math.PI / 180;
const km = (a, b, c, d) => { // lon,lat,lon,lat
  const s = Math.sin((d - b) * RAD / 2), t = Math.sin((c - a) * RAD / 2);
  return 12742 * Math.asin(Math.min(1, Math.sqrt(s * s + Math.cos(b * RAD) * Math.cos(d * RAD) * t * t)));
};
const fold = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[’'`.]/g, '').replace(/[-–]/g, ' ').trim();

/* ---------- search ---------- */
let P = [], names = {};
const abbr = { usa: 'US', us: 'US', america: 'US', uk: 'GB', england: 'GB', scotland: 'GB', wales: 'GB', uae: 'AE', holland: 'NL', korea: 'KR', turkey: 'TR', czechia: 'CZ' };
const add = rows => { for (const r of rows) { const [n, cc, ad, la, lo, al] = r.split('|'); P.push({ n, cc, ad, la: +la, lo: +lo, f: fold(n), g: al ? fold(al) : '' }); } };
const first = once(() => Promise.all([load('places-1.json'), load('countries.json')]).then(([a, c]) => { names = Object.fromEntries(c); add(a); }));
const rest2 = once(() => first().then(() => load('places-2.json')).then(add));
rest2().catch(() => {});
async function search(q) {
  await first(); if (q.length > 2) await rest2().catch(() => {}); // the big towns still work without the long list
  const [head, ...rest] = q.split(',').map(fold), k = rest.filter(Boolean), hit = [];
  if (!head) return [];
  for (let i = 0; i < P.length; i++) {
    const p = P[i]; let s = 9;
    for (const f of [p.f, p.g]) {
      if (!f) continue;
      const j = f.indexOf(head); if (j < 0) continue;
      s = Math.min(s, f === head ? 0 : j === 0 ? 1 : f[j - 1] === ' ' ? 2 : 4);
    }
    if (s > 3) continue;
    if (k.length && !k.every(w => abbr[w] === p.cc || w === p.cc.toLowerCase() || fold(p.ad).startsWith(w) || fold(names[p.cc] || '').startsWith(w))) continue;
    // exact names win, but a tiny exact match must not hide a famous longer one
    hit.push([s === 0 ? Math.log(i + 2) - 3.2 : Math.log(i + 2) + s, p]);
  }
  return hit.sort((a, b) => a[0] - b[0]).slice(0, 7).map(([, p]) => ({ name: p.n, cc: p.cc, area: p.ad, country: names[p.cc] || p.cc, lat: p.la, lng: p.lo }));
}

// the town a photo belongs to: close by, but a well-known place wins over a hamlet next to it
async function near({ lat, lng }) {
  await first(); await rest2().catch(() => {}); let b = null, m = 1e9; const cos = Math.max(.05, Math.cos(lat * RAD));
  for (let i = 0; i < P.length; i++) { const p = P[i]; if (Math.abs(p.la - lat) > .6 || Math.abs(p.lo - lng) * cos > .6 || /^(Region|Country|State|Union territory)$/.test(p.ad)) continue; const d = km(lng, lat, p.lo, p.la), s = d + 2.2 * Math.log(i + 2); if (d < 60 && s < m) { m = s; b = p; } }
  return b && { name: b.n, cc: b.cc, area: b.ad, country: names[b.cc] || b.cc, lat: b.la, lng: b.lo };
}

/* ---------- small binary heap ---------- */
class Heap {
  constructor() { this.k = []; this.v = []; }
  push(k, v) { const K = this.k, V = this.v; let i = K.length; K.push(k); V.push(v);
    while (i) { const p = (i - 1) >> 1; if (K[p] <= k) break; K[i] = K[p]; V[i] = V[p]; i = p; } K[i] = k; V[i] = v; }
  pop() { const K = this.k, V = this.v, r = V[0], k = K.pop(), v = V.pop(), n = K.length;
    if (n) { let i = 0; for (;;) { let c = 2 * i + 1; if (c >= n) break; if (c + 1 < n && K[c + 1] < K[c]) c++; if (K[c] >= k) break; K[i] = K[c]; V[i] = V[c]; i = c; } K[i] = k; V[i] = v; }
    return r; }
  get size() { return this.k.length; }
}

/* ---------- roads and railways ---------- */
const FACTOR = { road: [1, 1.22, 1.9, 4], rail: [1, 1, 1, 3] };
const nets = {};
function decode(s) {
  const o = []; let i = 1, x = 0, y = 0;
  const num = () => { let r = 0, h = 0, b; do { b = s.charCodeAt(i++) - 63; r |= (b & 31) << h; h += 5; } while (b >= 32); return r & 1 ? ~(r >> 1) : r >> 1; };
  while (i < s.length) { x += num(); y += num(); o.push(x / 1000, y / 1000); }
  return o;
}
// The road map's lines only meet where they end, and some roads stop just short of the one they join (the A9 at
// Narbonne ends half a kilometre beside the road to Toulouse, so Barcelona to Nice went round by Clermont-Ferrand).
// A dead end within 3 km of another road is linked to that road's nearest point, which becomes a junction.
function join(L) {
  const key = (x, y) => Math.round(x * 1000) * 1e6 + Math.round(y * 1000), deg = new Map(), G = new Map(), C = .02, cell = (x, y) => Math.floor(x / C) * 1e5 + Math.floor(y / C);
  for (const { p, k } of L) if (k !== 3) for (const i of [0, p.length - 2]) { const q = key(p[i], p[i + 1]); deg.set(q, (deg.get(q) || 0) + 1); }
  L.forEach(({ p, k }, l) => { if (k !== 3) for (let i = 0; i < p.length; i += 2) { const c = cell(p[i], p[i + 1]); let g = G.get(c); if (!g) G.set(c, g = []); g.push(l, i); } });
  const cuts = new Map(), links = [];
  L.forEach(({ p, k }, l) => { if (k === 3) return;
    for (const i of [0, p.length - 2]) { const x = p[i], y = p[i + 1]; if (deg.get(key(x, y)) !== 1) continue;
      let b = 3, bl = -1, bi = 0; const cx = Math.floor(x / C), cy = Math.floor(y / C);
      for (let u = -1; u <= 1; u++) for (let v = -1; v <= 1; v++) { const g = G.get((cx + u) * 1e5 + cy + v); if (g) for (let j = 0; j < g.length; j += 2) { if (g[j] === l) continue; const q = L[g[j]].p, d = km(x, y, q[g[j + 1]], q[g[j + 1] + 1]); if (d < b) { b = d; bl = g[j]; bi = g[j + 1]; } } }
      if (bl < 0) continue; const q = L[bl].p; if (bi > 0 && bi < q.length - 2) { let s = cuts.get(bl); if (!s) cuts.set(bl, s = new Set()); s.add(bi); }
      if (b > .001) links.push({ p: [x, y, q[bi], q[bi + 1]], k }); } });
  const out = [];
  L.forEach((l, i) => { const s = cuts.get(i); if (!s) return out.push(l); let a = 0; for (const j of [...s].sort((x, y) => x - y)) { out.push({ p: l.p.slice(a, j + 2), k: l.k }); a = j; } out.push({ p: l.p.slice(a), k: l.k }); });
  return out.concat(links);
}
const net = kind => (nets[kind] ||= once(() => load(kind + 's.json').then(rows => {
  const id = new Map(), N = [], E = [];
  const node = (x, y) => { const k = Math.round(x * 1000) * 1e6 + Math.round(y * 1000); let n = id.get(k); if (n === undefined) { id.set(k, n = N.length); N.push({ x, y, e: [], c: -1 }); } return n; };
  let L = rows.map(r => ({ p: decode(r), k: +r[0] })).filter(l => l.p.length >= 4);
  if (kind === 'road') L = join(L);
  for (const { p, k } of L) {
    const m = p.length; let len = 0, x0 = 999, x1 = -999, y0 = 999, y1 = -999;
    for (let i = 0; i < m; i += 2) { if (i) len += km(p[i - 2], p[i - 1], p[i], p[i + 1]); x0 = Math.min(x0, p[i]); x1 = Math.max(x1, p[i]); y0 = Math.min(y0, p[i + 1]); y1 = Math.max(y1, p[i + 1]); }
    const a = node(p[0], p[1]), b = node(p[m - 2], p[m - 1]), f = FACTOR[kind][k];
    N[a].e.push(E.length); N[b].e.push(E.length); E.push({ a, b, p, len, f, x0, x1, y0, y1, ferry: k === 3 });
  }
  let c = 0; // connected parts
  for (let s = 0; s < N.length; s++) if (N[s].c < 0) { const q = [s]; N[s].c = c; while (q.length) { const n = q.pop(); for (const e of N[n].e) for (const o of [E[e].a, E[e].b]) if (N[o].c < 0) { N[o].c = c; q.push(o); } } c++; }
  return { N, E };
})))();
// closest point of each connected part to a place
function snaps({ N, E }, x, y) {
  const cos = Math.cos(y * RAD), best = new Map();
  for (const R of [.4, 1.2, 2.5]) {
    const Rx = R / Math.max(.2, cos);
    for (let i = 0; i < E.length; i++) {
      const e = E[i]; if (e.ferry || e.x0 > x + Rx || e.x1 < x - Rx || e.y0 > y + R || e.y1 < y - R) continue;
      const p = e.p, c = N[e.a].c;
      for (let j = 2; j < p.length; j += 2) {
        const ax = (p[j - 2] - x) * cos, ay = p[j - 1] - y, dx = (p[j] - p[j - 2]) * cos, dy = p[j + 1] - p[j - 1], L = dx * dx + dy * dy;
        const t = L ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / L)) : 0, d = Math.hypot(ax + t * dx, ay + t * dy);
        const b = best.get(c); if (d < R && (!b || d < b.d)) best.set(c, { d, e: i, j, x: p[j - 2] + t * (p[j] - p[j - 2]), y: p[j - 1] + t * dy });
      }
    }
    if (best.size && [...best.values()].some(b => b.d < R)) if (R >= 1.2 || best.size > 1 || [...best.values()][0].d < .2) break;
  }
  return best;
}
const cut = (e, s, toB) => toB ? [s.x, s.y, ...e.p.slice(s.j)] : [s.x, s.y, ...rev(e.p.slice(0, s.j))];
const rev = p => { const o = []; for (let i = p.length - 2; i >= 0; i -= 2) o.push(p[i], p[i + 1]); return o; };
const length = p => { let l = 0; for (let i = 2; i < p.length; i += 2) l += km(p[i - 2], p[i - 1], p[i], p[i + 1]); return l; };
async function land(kind, A, B) {
  const G = await net(kind), { N, E } = G, sa = snaps(G, A.lng, A.lat), sb = snaps(G, B.lng, B.lat);
  let c = -1, m = 1e9; for (const [k, a] of sa) { const b = sb.get(k); if (b && a.d + b.d < m) { m = a.d + b.d; c = k; } }
  if (c < 0) return null;
  const s = sa.get(c), t = sb.get(c), es = E[s.e], et = E[t.e];
  let direct = null;
  if (s.e === t.e) { const f = t.j > s.j || (t.j === s.j && km(es.p[s.j - 2], es.p[s.j - 1], t.x, t.y) > km(es.p[s.j - 2], es.p[s.j - 1], s.x, s.y));
    direct = f ? [s.x, s.y, ...es.p.slice(s.j, t.j), t.x, t.y] : rev([t.x, t.y, ...es.p.slice(t.j, s.j), s.x, s.y]); }
  const g = new Float64Array(N.length).fill(Infinity), from = new Int32Array(N.length).fill(-1), done = new Uint8Array(N.length), H = new Heap();
  const h = n => km(N[n].x, N[n].y, t.x, t.y), end = new Map([[et.a, length(cut(et, t, false)) * et.f]]);
  end.set(et.b, Math.min(end.get(et.b) ?? Infinity, length(cut(et, t, true)) * et.f));
  for (const [n, to] of [[es.a, false], [es.b, true]]) { const v = length(cut(es, s, to)) * es.f; if (v < g[n]) { g[n] = v; from[n] = -2 - to; H.push(v + h(n), n); } }
  let best = direct ? length(direct) * es.f : Infinity, last = -1;
  while (H.size) {
    const k = H.k[0], n = H.pop(); if (k >= best) break; if (done[n]) continue; done[n] = 1;
    if (end.has(n) && g[n] + end.get(n) < best) { best = g[n] + end.get(n); last = n; }
    for (const i of N[n].e) { const e = E[i], o = e.a === n ? e.b : e.a, v = g[n] + e.len * e.f; if (v < g[o]) { g[o] = v; from[o] = i; H.push(v + h(o), o); } }
  }
  let p;
  if (last < 0) { if (!direct) return null; p = direct; }
  else {
    const parts = [rev(cut(et, t, last === et.b && !(last === et.a && end.get(last) === length(cut(et, t, false)) * et.f)))];
    let n = last; while (from[n] >= 0) { const e = E[from[n]]; parts.push(e.b === n ? e.p : rev(e.p)); n = e.b === n ? e.a : e.b; }
    parts.push(cut(es, s, from[n] === -3)); p = parts.reverse().flat();
  }
  const q = [A.lng, A.lat, ...p, B.lng, B.lat], air = km(A.lng, A.lat, B.lng, B.lat);
  return length(q) > air * 5 + 60 ? null : q;
}

/* ---------- sea lanes: A* over a 0.1° water grid, coarse first, then fine inside that corridor ---------- */
const W = 3600, Hh = 1800, C = 5, w = W / C, hh = Hh / C; 
const seaGrid = once(() => load('sea.json').then(rows => {
  const f = new Uint8Array(W * Hh), c = new Uint8Array(w * hh);
  rows.forEach((r, y) => { let x = 0, on = 0; for (const n of r) { if (on) for (let i = x; i < x + n; i++) { f[y * W + i] = 1; c[((y / C) | 0) * w + ((i / C) | 0)] = 1; } x += n; on ^= 1; } });
  return { f, c };
}));
function astar(ok, W, Hh, s, t) {
  const g = new Map([[s, 0]]), from = new Map(), done = new Set(), Q = new Heap(), cell = 180 / Hh;
  const lat = n => 90 - (((n / W) | 0) + .5) * cell, lon = n => (n % W + .5) * cell;
  const hx = lon(t), hy = lat(t); Q.push(0, s);
  while (Q.size) {
    const n = Q.pop(); if (n === t) { const o = [n]; let k = n; while (from.has(k)) o.push(k = from.get(k)); return o.reverse(); }
    if (done.has(n)) continue; done.add(n);
    const y = (n / W) | 0, x = n % W, cs = Math.max(.05, Math.cos(lat(n) * RAD));
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
      if (!dx && !dy) continue; const v = y + dy; if (v < 0 || v >= Hh) continue;
      const m = v * W + (x + dx + W) % W; if (!ok(m) || done.has(m)) continue;
      const d = g.get(n) + 111.2 * cell * Math.hypot(dx * cs, dy);
      if (d < (g.get(m) ?? Infinity)) { g.set(m, d); from.set(m, n); Q.push(d + .985 * km(lon(m), lat(m), hx, hy), m); }
    }
  }
  return null;
}
async function ship(A, B) {
  const { f, c } = await seaGrid();
  const port = p => { const x = Math.floor((p.lng + 180) * 10), y = Math.floor((90 - p.lat) * 10); let b = -1, m = 1e9;
    for (let r = 0; r <= 45; r++) { for (let j = -r; j <= r; j++) for (let i = -r; i <= r; i++) { if (Math.max(Math.abs(i), Math.abs(j)) !== r || y + j < 0 || y + j >= Hh) continue; const n = (y + j) * W + ((x + i) % W + W) % W; if (f[n]) { const d = Math.hypot(i * Math.cos(p.lat * RAD), j); if (d < m) { m = d; b = n; } } } if (b >= 0 && r > m) break; }
    return b; };
  const s = port(A), t = port(B); if (s < 0 || t < 0) return null;
  const co = n => ((((n / W) | 0) / C) | 0) * w + (((n % W) / C) | 0);
  const rough = astar(n => c[n], w, hh, co(s), co(t)); let path = null;
  if (rough) { const near = new Uint8Array(w * hh); for (const n of rough) for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) { const y = ((n / w) | 0) + j; if (y >= 0 && y < hh) near[y * w + (n % w + i + w) % w] = 1; } path = astar(n => f[n] && near[co(n)], W, Hh, s, t); }
  path ||= astar(n => f[n], W, Hh, s, t); if (!path) return null;
  const X = [], Y = []; path.forEach((n, i) => { let x = n % W; if (i) x += Math.round((X[i - 1] - x) / W) * W; X.push(x); Y.push((n / W) | 0); });
  const see = (a, b) => { const k = Math.ceil(Math.max(Math.abs(X[b] - X[a]), Math.abs(Y[b] - Y[a])) * 2) || 1; for (let i = 0; i <= k; i++) { const x = Math.round(X[a] + (X[b] - X[a]) * i / k), y = Math.round(Y[a] + (Y[b] - Y[a]) * i / k); if (!f[y * W + (x % W + W) % W]) return false; } return true; };
  let keep = [0], i = 0; while (i < X.length - 1) { let j = Math.min(X.length - 1, i + 250); while (j > i + 1 && !see(i, j)) j -= Math.max(1, (j - i) >> 5); keep.push(i = j); }
  let q = keep.map(i => [X[i] / 10 - 179.95, 89.95 - Y[i] / 10]);
  for (let r = 0; r < 3; r++) { const o = [q[0]]; for (let i = 1; i < q.length; i++) { const [a, b] = q[i - 1], [d, e] = q[i]; o.push([a * .78 + d * .22, b * .78 + e * .22], [a * .22 + d * .78, b * .22 + e * .78]); } o.push(q.at(-1)); q = o; }
  return [A.lng, A.lat, ...q.flat(), B.lng, B.lat];
}

/* ---------- direct lines ---------- */
function arc(A, B, n = 160) {
  const v = p => [Math.cos(p.lat * RAD) * Math.cos(p.lng * RAD), Math.cos(p.lat * RAD) * Math.sin(p.lng * RAD), Math.sin(p.lat * RAD)], a = v(A), b = v(B);
  const w = Math.acos(Math.max(-1, Math.min(1, a[0] * b[0] + a[1] * b[1] + a[2] * b[2]))), o = [];
  for (let i = 0; i <= n; i++) { const t = i / n, s = Math.sin(w), p = w < 1e-6 ? 1 - t : Math.sin((1 - t) * w) / s, q = w < 1e-6 ? t : Math.sin(t * w) / s, [x, y, z] = [0, 1, 2].map(k => a[k] * p + b[k] * q); o.push(Math.atan2(y, x) / RAD, Math.atan2(z, Math.hypot(x, y)) / RAD); }
  return o;
}
async function route(A, B, mode) {
  let p = null, note = '';
  if (mode === 'car' || mode === 'bus' || mode === 'bike' || mode === 'cycle' || mode === 'scooter') { p = await land('road', A, B); if (!p) note = 'No road link found, so this is drawn as a direct line.'; }
  if (mode === 'train') { p = await land('rail', A, B); if (!p) note = 'No railway link found, so this is drawn as a direct line.'; }
  if (mode === 'ship') { p = await ship(A, B); if (!p) note = 'No sea route found, so this is drawn as a direct line.'; }
  p ||= arc(A, B);
  for (let i = 2; i < p.length; i += 2) p[i] += Math.round((p[i - 2] - p[i]) / 360) * 360;
  return { path: p, km: length(p), note };
}
onmessage = async ({ data: { id, q, a, b, mode, spot } }) => {
  try { postMessage({ id, ok: spot ? await near(spot) : q !== undefined ? await search(q) : await route(a, b, mode) }); }
  catch (e) { postMessage({ id, err: String(e && e.message || e) }); }
};
