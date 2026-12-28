// Trip timeline and drawing. All sizes are in pixels on a 1080 x 1920 frame.
const Engine = (() => {
  const T = THREE, R = Math.PI / 180, FOV = 30 * R;
  // Frame shapes. Sizes and positions were laid out for the tall 1080 x 1920 frame; Z shrinks type and prints on the
  // shorter frames, and yt / yb place things the same distance from the top or the bottom as on the tall frame.
  const SHAPES = { tall: [1080, 1920], portrait: [1080, 1350], square: [1080, 1080], wide: [1920, 1080] }; // 9:16, 4:5, 1:1, 16:9
  let FW = 1080, FH = 1920, D = 1 / (2 * Math.tan(FOV / 2) * FW / FH), Z = 1;
  const yt = v => v * Z, yb = v => FH - (1920 - v) * Z;
  const TILT = .66, VT = .86; // map tilt, vehicle camera tilt (from straight down)
  const mx = lng => lng / 360 + .5, my = lat => .5 - Math.asinh(Math.tan(Math.max(-84, Math.min(84, lat)) * R)) / (2 * Math.PI);
  const cl = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x)), ss = (a, b, x) => { const t = cl((x - a) / (b - a)); return t * t * (3 - 2 * t); }, mix = (a, b, t) => a + (b - a) * t;
  const back = t => { t = cl(t); const u = t - 1; return 1 + 2.4 * u * u * u + 1.4 * u * u; };

  /* ---------- looks ---------- */
  // Each look sets the fonts, the sign colours, the map's colour grade and a finish over the whole frame.
  // Fonts other than Barlow are the ones built into iOS; elsewhere the next one in the list is used.
  const STYLES = {
    classic: { head: '"Barlow Condensed"', body: 'Barlow', cap: '"Barlow Condensed"', up: false, light: 0, grade: [1, [1, 1, 1], 1, 0], sign: ['#fff', '#0c2b30', '#4c6a70'], ink: '#24343a', bars: 0, vignette: 0, paper: 0 },
    cinematic: { head: '"Avenir Next Condensed", "Barlow Condensed"', body: '"Avenir Next", Barlow', cap: '"Avenir Next", Barlow', up: true, light: 0, grade: [.72, [1.06, 1, .9], 1.1, .02], sign: ['rgba(8,12,16,.82)', '#fff', 'rgba(255,255,255,.72)'], ink: '#1d1d1d', bars: 132, vignette: .42, paper: 0 },
    postcard: { head: '"American Typewriter", Georgia, serif', body: '"American Typewriter", Georgia, serif', cap: '"Snell Roundhand", "Noteworthy", "Bradley Hand", cursive', up: false, light: 0, grade: [.72, [1.1, 1, .8], .94, .07], sign: ['#f5ead2', '#5a3b22', '#8a6a4a'], ink: '#4a3220', bars: 0, vignette: .36, paper: 1, frame: '#f5ead2' },
    minimal: { head: '"Avenir Next", "Helvetica Neue", Barlow', body: '"Avenir Next", "Helvetica Neue", Barlow', cap: '"Avenir Next", "Helvetica Neue", Barlow', up: false, light: 1, grade: [.4, [1, 1.01, 1.03], .82, .13], sign: ['rgba(255,255,255,.94)', '#111', '#777'], ink: '#222', bars: 0, vignette: 0, paper: 0, flat: true }
  };
  let ST = STYLES.classic;
  const TONE = { gradeS: { value: 1 }, gradeT: { value: new T.Vector3(1, 1, 1) }, gradeK: { value: 1 }, gradeL: { value: 0 } };
  const GRADE = 'uniform float gradeS,gradeK,gradeL;uniform vec3 gradeT;vec3 grade(vec3 c){float y=dot(c,vec3(.299,.587,.114));c=mix(vec3(y),c,gradeS)*gradeT;return clamp((c-.5)*gradeK+.5+gradeL,0.,1.);}';
  function look(name) { ST = STYLES[name] || STYLES.classic; const [a, b, c, d] = ST.grade; TONE.gradeS.value = a; TONE.gradeT.value.set(...b); TONE.gradeK.value = c; TONE.gradeL.value = d; }
  const upper = s => ST.up ? String(s).toUpperCase() : s;

  /* ---------- drawing surfaces ---------- */
  const gl = document.createElement('canvas'), ren = new T.WebGLRenderer({ canvas: gl, antialias: true, alpha: true, preserveDrawingBuffer: true });
  ren.autoClear = false; ren.shadowMap.enabled = true; ren.shadowMap.type = T.PCFSoftShadowMap;
  const map = new T.Scene(), mcam = new T.PerspectiveCamera(30, FW / FH, .01, 60), quad = new T.PlaneGeometry(1, 1);
  function shape(name) { const [w, h] = SHAPES[name] || SHAPES.tall; if (w === FW && h === FH) return; FW = w; FH = h; D = 1 / (2 * Math.tan(FOV / 2) * FW / FH); Z = Math.min(1, FH / 1920 * 1.45); mcam.aspect = FW / FH; mcam.updateProjectionMatrix(); gm.uniforms.fr.value.set(FW, FH); }
  const vs = new T.Scene(), vcam = new T.OrthographicCamera(-1.1, 1.1, 1.1, -1.1, .1, 20), rig = new T.Group();
  vcam.up.set(0, 0, 1); vcam.position.set(0, -6 * Math.sin(VT), 6 * Math.cos(VT)); vcam.lookAt(0, 0, 0); vs.add(rig);
  vs.add(new T.HemisphereLight('#dcefff', '#7a6a55', 1.7)); const sun = new T.DirectionalLight('#fff3df', 3.1); sun.position.set(-2.2, -1.4, 4); sun.castShadow = true; sun.shadow.mapSize.set(1024, 1024); sun.shadow.radius = 5; sun.shadow.bias = -.002;
  Object.assign(sun.shadow.camera, { left: -1.4, right: 1.4, top: 1.4, bottom: -1.4, near: .5, far: 9 }); vs.add(sun);
  const floor = new T.Mesh(new T.PlaneGeometry(6, 6), new T.ShadowMaterial({ opacity: .42 })); floor.receiveShadow = true; vs.add(floor);
  const dark = new T.MeshBasicMaterial({ color: 0, transparent: true, opacity: .3 });
  let S = 1; // output scale
  function size(cv, w) { S = w / FW; cv.width = w; cv.height = Math.round(FH * S); ren.setPixelRatio(1); ren.setSize(cv.width, cv.height, false); }

  // phones drop the 3D context when memory is short or the app is left; rebuild from scratch when it returns
  let lost = false;
  gl.addEventListener('webglcontextlost', e => { e.preventDefault(); lost = true; api.onlost?.(); });
  gl.addEventListener('webglcontextrestored', () => { lost = false; for (const t of tiles.values()) if (t.ok) { t.tex.dispose(); t.mesh.material.dispose(); } tiles.clear(); white.needsUpdate = true; api.onload?.(); });

  /* ---------- satellite tiles ---------- */
  const tiles = new Map(), GAIN = 1.22; let have = null, tick = 0;
  const ready = fetch('data/tiles.json').then(r => r.json()).then(a => { have = new Map(a); });
  const mat = (tex, raw) => new T.ShaderMaterial({ uniforms: { m: { value: tex }, g: { value: GAIN }, a: { value: 1 }, r: { value: raw ? 1 : 0 }, ...TONE }, transparent: true, depthTest: false, depthWrite: false, vertexShader: 'varying vec2 u;void main(){u=vec2(uv.x,1.-uv.y);gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}', fragmentShader: 'varying vec2 u;uniform sampler2D m;uniform float g,a,r;' + GRADE + 'void main(){vec3 c=texture2D(m,u).rgb;gl_FragColor=vec4(grade(r>.5?c:1.-exp(-c*c*g*1.25-c*g*.62)),a);}' });
  const packs = new Map(); // tiles travel in small JSON packs: [[key, base64 webp], ...]
  // Closer than level 5 the bundled map runs out. In the iPhone app, Apple Maps satellite tiles (levels 6 to DZ) are
  // fetched on demand when there is a connection; a tile that can't be had is left out for the session and the level
  // below stands in for it, so the map is never empty and an export never waits on it.
  const DZ = 17, dead = new Set(), detail = () => !!window.nativeTile && navigator.onLine !== false;
  // The map type: the bundled NASA satellite map with Apple Maps close-ups, or, when there is a connection, Apple Maps
  // at every level as satellite with labels ("hybrid") or the standard street map. Offline, the satellite map stands in.
  let kind = 'satellite';
  const styled = () => kind !== 'satellite' && detail(), fromApple = a => a > 5 || styled();
  function setKind(k) { k = ['hybrid', 'standard'].includes(k) ? k : 'satellite'; if (k === kind) return; kind = k; for (const t of tiles.values()) if (t.ok) { t.tex.dispose(); t.mesh.material.dispose(); } tiles.clear(); dead.clear(); }
  const avail = (a, X, Y) => !fromApple(a) ? have.has(`${a}_${X}_${Y}`) : detail() && !dead.has(`${a}_${X}_${Y}`);
  let used = false, apple = false; // whether this frame, and this trip so far, drew an Apple Maps tile, for the credits
  // base64 to a Blob by the browser's own decoder: a JavaScript loop over a 4 MB pack held up drawing for a moment
  const blob = (b, type) => fetch(`data:${type};base64,${b}`).then(r => r.blob());
  async function pack(key) {
    if (fromApple(+key.split('_')[0])) { const [z, x, y] = key.split('_').map(Number); let b = await window.nativeTile(z, x, y, kind).catch(() => null); if (!b) { await new Promise(r => setTimeout(r, 600)); b = await window.nativeTile(z, x, y, kind); } if (!b) throw Error('no tile'); return b; }
    const n = have.get(key);
    if (!packs.has(n)) packs.set(n, fetch(`t/${n}.json`).then(r => { if (!r.ok) throw Error(r.status); return r.json(); }).then(async a => new Map(await Promise.all(a.map(async ([k, b]) => [k, await blob(b, 'image/webp')])))).catch(e => { packs.delete(n); throw e; }));
    return (await packs.get(n)).get(key);
  }
  function tile(key) {
    let t = tiles.get(key); if (t) { t.used = ++tick; return t; }
    t = { used: ++tick, ok: false }; tiles.set(key, t);
    t.wait = pack(key).then(b => createImageBitmap(b)).then(im => {
      const x = new T.Texture(im); x.flipY = false; x.anisotropy = 8; x.minFilter = T.LinearMipmapLinearFilter; x.needsUpdate = true; x.onUpdate = () => { im.close(); x.onUpdate = null; };
      t.tex = x; t.mesh = new T.Mesh(quad, mat(x, fromApple(+key.split('_')[0]))); t.mesh.frustumCulled = false; t.ok = true; api.onload?.();
    }).catch(() => { if (fromApple(+key.split('_')[0])) { dead.add(key); tiles.delete(key); api.onload?.(); return; } t.fail = (t.fail || 0) + 1; setTimeout(() => tiles.get(key) === t && tiles.delete(key), 1500 * t.fail); });
    return t;
  }
  function trim(keep) {
    const N = detail() ? 48 : 22; if (tiles.size <= N) return;
    for (const [k, t] of [...tiles].filter(([k, t]) => t.ok && !keep.has(k) && !/^[01]_/.test(k)).sort((a, b) => a[1].used - b[1].used).slice(0, tiles.size - N)) { t.tex.dispose(); t.mesh.material.dispose(); tiles.delete(k); }
  }
  function ground(c, sx, sy) { const s = Math.sin(c.p), k = Math.cos(c.p), Y = sy * D / Math.max(.05, D * k - sy * s); return [c.x + sx * (D + Y * s) / D * c.W, c.y - Y * c.W]; }
  function needed(c, w) {
    const top = FH / FW / 2, q = [ground(c, -.5, top), ground(c, .5, top), ground(c, -.5, -top), ground(c, .5, -top)];
    const x0 = Math.min(...q.map(a => a[0])), x1 = Math.max(...q.map(a => a[0])), y0 = Math.min(...q.map(a => a[1])), y1 = Math.max(...q.map(a => a[1]));
    // bundled tiles are 2048 px; detail tiles are 512 px, so they are two levels further in for the same sharpness
    const L5 = Math.log2(w / c.W / 2048 * .72), lv = (L5 > 5 || styled()) && detail() ? Math.max(styled() ? 0 : 5, Math.log2(w / c.W / 512 * .72)) : L5, K = cl(Math.ceil(lv), 0, detail() ? DZ : 5), list = new Map(); // the sharper level fades in over the one below
    list.K = K; list.a = K ? ss(0, .4, lv - K + 1) : 1;
    for (const k of new Set([0, Math.min(5, K), Math.max(0, K - 1), K])) { const n = 2 ** k;
      for (let y = Math.max(0, Math.floor(y0 * n)); y <= Math.min(n - 1, Math.floor(y1 * n)); y++) for (let x = Math.floor(x0 * n); x <= Math.floor(x1 * n); x++) {
        let a = k, X = x, Y = y; while (a > 3 && !avail(a, ((X % 2 ** a) + 2 ** a) % 2 ** a, Y)) { a--; X = Math.floor(X / 2); Y >>= 1; }
        const m = 2 ** a, key = `${a}_${((X % m) + m) % m}_${Y}`; list.set(key + '@' + Math.floor(X / m), { key, k: a, X, Y, n: m });
      } }
    return Object.assign([...list.values()], { K, a: list.a });
  }
  function drawMap(c, w) {
    const L = needed(c, w); map.clear(); let miss = 0; used = false;
    for (const { key, k, X, Y, n } of L) { const t = tile(key); if (!t.ok) { miss++; continue; } if (fromApple(k)) used = apple = true;
      const m = t.mesh.parent ? new T.Mesh(quad, t.mesh.material) : t.mesh; m.frustumCulled = false; m.renderOrder = k; m.material.uniforms.a.value = k === L.K ? L.a : 1; m.position.set(((X + .5) / n - c.x) / c.W, -((Y + .5) / n - c.y) / c.W, 0); m.scale.set(1.0015 / n / c.W, 1.0015 / n / c.W, 1); map.add(m); }
    mcam.position.set(0, -D * Math.sin(c.p), D * Math.cos(c.p)); mcam.up.set(0, 1, 0); mcam.lookAt(0, 0, 0);
    ren.setViewport(0, 0, gl.width, gl.height); ren.setScissorTest(false); ren.setClearColor('#0d2c52', 1); ren.clear(); ren.render(map, mcam);
    trim(new Set(L.map(l => l.key))); return miss;
  }
  const project = (c, x, y, z = 0) => { const X = (x - c.x) / c.W, Y = -(y - c.y) / c.W, s = Math.sin(c.p), k = Math.cos(c.p), d = D + Y * s - z * k; return d < .1 ? null : [FW * (.5 + X / d * D), FH / 2 - (Y * k + z * s) / d * D * FW]; };

  /* ---------- globe for the opening ---------- */
  const gs = new T.Scene(), gcam = new T.OrthographicCamera(-.5, .5, .5, -.5, 0, 2), white = new T.DataTexture(new Uint8Array([13, 44, 82, 255]), 1, 1); white.needsUpdate = true;
  const gm = new T.ShaderMaterial({ transparent: true, depthTest: false, uniforms: { m: { value: [white, white, white, white] }, raw: { value: 0 }, c: { value: new T.Vector2() }, fr: { value: new T.Vector2(1080, 1920) }, R: { value: 430 }, k: { value: 1 }, g: { value: GAIN }, ...TONE },
    vertexShader: 'varying vec2 u;void main(){u=uv-.5;gl_Position=vec4(position.xy*2.,0.,1.);}',
    fragmentShader: `varying vec2 u;uniform sampler2D m[4];uniform vec2 c,fr;uniform float R,k,g,raw;${GRADE}
float h(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
void main(){vec2 p=u*fr;float r=length(p)/R;vec3 o=mix(vec3(.008,.03,.07),vec3(.03,.09,.17),1.-abs(u.y)*1.6);
vec2 q=floor(p/9.);float s=h(q);if(s>.9965)o+=smoothstep(3.2,.4,length(fract(p/9.)*9.-4.5))*(s-.9965)*240.;
o+=vec3(.16,.42,.75)*exp(-max(r-1.,0.)*9.)*.9;float e=smoothstep(1.,1.-2./R,r);
if(r<1.){vec2 d=p/R;float z=sqrt(max(0.,1.-dot(d,d))),y=d.y*cos(c.y)+z*sin(c.y),w=z*cos(c.y)-d.y*sin(c.y);
float lon=c.x+atan(d.x,w),lat=asin(clamp(y,-1.,1.));vec2 t=vec2(fract(lon/6.2831853+.5),.5-log(tan(.7853982+clamp(lat,-1.47,1.47)*.5))/6.2831853);t.y=clamp(t.y,.001,.999);
vec2 f=t*2.,i=min(floor(f),1.);f=f-i;vec3 a=i.y<.5?(i.x<.5?texture2D(m[0],f).rgb:texture2D(m[1],f).rgb):(i.x<.5?texture2D(m[2],f).rgb:texture2D(m[3],f).rgb);
if(raw<.5)a=1.-exp(-a*a*g*1.25-a*g*.62);float n=mix(1.,.42+.62*pow(z,.55),clamp(1500./R-.4,0.,1.));a*=n;a+=vec3(.22,.5,.85)*pow(1.-z,3.)*.75*clamp(1500./R-.4,0.,1.);o=mix(o,grade(a),e);}
gl_FragColor=vec4(o,k);}` });
  const gq = new T.Mesh(new T.PlaneGeometry(1, 1), gm); gq.frustumCulled = false; gs.add(gq);
  const GK = ['1_0_0', '1_1_0', '1_0_1', '1_1_1'], globeA = c => c.globe ? ss(Math.log(.045), Math.log(.12), Math.log(c.W)) : 0;
  const globeR = c => FW / (c.W * 2 * Math.PI * Math.cos(latOf(c.y))), latOf = y => Math.atan(Math.sinh(Math.PI * (1 - 2 * y)));
  function drawGlobe(c, a) {
    let miss = 0; GK.forEach((k, i) => { const t = tile(k); if (t.ok) { if (t.tex.minFilter !== T.LinearFilter) { t.tex.minFilter = T.LinearFilter; t.tex.needsUpdate = false; } gm.uniforms.m.value[i] = t.tex; } else { miss++; gm.uniforms.m.value[i] = white; } });
    gm.uniforms.raw.value = styled() ? 1 : 0; gm.uniforms.c.value.set((c.x - .5) * 2 * Math.PI, latOf(c.y)); gm.uniforms.R.value = globeR(c); gm.uniforms.k.value = a; ren.setViewport(0, 0, gl.width, gl.height); ren.setScissorTest(false); ren.render(gs, gcam); return miss;
  }
  function onGlobe(c, x, y) { const R0 = globeR(c), a = latOf(c.y), b = latOf(y), l = (x - c.x) * 2 * Math.PI, z = Math.sin(a) * Math.sin(b) + Math.cos(a) * Math.cos(b) * Math.cos(l); return z < .04 ? null : [FW / 2 + R0 * Math.cos(b) * Math.sin(l), FH / 2 - R0 * (Math.cos(a) * Math.sin(b) - Math.sin(a) * Math.cos(b) * Math.cos(l))]; }

  /* ---------- timeline ---------- */
  const VERB = { plane: 'by plane', car: 'by car', bus: 'by bus', train: 'by train', bike: 'by motorbike', cycle: 'by bicycle', scooter: 'by scooter', ship: 'by ship', walk: 'on foot' };
  const SPEED = { plane: 700, car: 70, bus: 55, train: 90, bike: 60, cycle: 16, scooter: 35, ship: 30, walk: 4.5 }; // km/h, for an estimate when no times were recorded
  // WebKit's canvas draws flag emoji as "?" boxes, so the end card draws flags from pictures (data/flags.json, made
  // from the flag-icons set) and falls back to the emoji only for a country that has none.
  const flags = new Map(), flagPack = () => flagPack.p ||= fetch('data/flags.json').then(r => r.json()).catch(e => { flagPack.p = null; throw e; });
  const flagImage = cc => { if (flags.has(cc)) return; flags.set(cc, undefined); flagPack().then(a => { if (!a[cc]) return flags.set(cc, null); const im = new Image(); im.onload = () => { flags.set(cc, im); api.onload?.(); }; im.onerror = () => flags.set(cc, null); im.src = 'data:image/webp;base64,' + a[cc]; }).catch(() => flags.delete(cc)); };
  const flag = cc => /^[A-Za-z]{2}$/.test(cc || '') ? String.fromCodePoint(...[...cc.toUpperCase()].map(c => 0x1F1E6 + c.charCodeAt(0) - 65)) : '';
  function stats(trip, legs, stops) { // the end card's extra line: time travelling, the longest journey, flags
    let h = 0; legs.forEach(l => h += l.hours ?? (l.km / (SPEED[l.mode] || 60) + (l.mode === 'plane' ? 1.5 : 0)));
    const i = legs.reduce((a, l, j) => l.km > legs[a].km ? j : a, 0), H = h < 1 ? `${Math.max(1, Math.round(h * 60))} min` : h < 48 ? `${Math.round(h)} h` : `${Math.round(h / 24)} days`;
    const firstDay = stops.find(s => s.at)?.at, lastDay = [...stops].reverse().find(s => s.at)?.at, days = firstDay && lastDay ? Math.floor(lastDay / 864e5) - Math.floor(firstDay / 864e5) + 1 : 0;
    const hill = legs.filter(l => l.alt), up = hill.reduce((a, l) => a + l.up, 0), climb = up >= 10 ? [`↑ ${height(trip, up)} climbed`, `highest ${height(trip, Math.max(...hill.map(l => l.top)))}`] : [];
    const ccs = [...new Set(stops.map(s => flag(s.cc) && s.cc.toUpperCase()).filter(Boolean))]; ccs.forEach(flagImage);
    return { flags: ccs.map(flag).join(' '), ccs, line: [days > 1 ? `${days} days` : days === 1 ? '1 day' : '', `${legs.some(l => l.hours) ? '' : 'about '}${H} on the way`, ...climb, !climb.length && legs.length > 1 ? `longest: ${stops[i].name} → ${stops[i + 1].name}` : ''].filter(Boolean).join('   ·   ') };
  }
  // "Day 2 · Tue 3 Jun" over a place's sign, when the trip knows when you got there (times are local wall-clock, kept as UTC)
  const range = stops => { const t = stops.map(s => s.at).filter(Boolean); if (!t.length) return ''; const a = new Date(Math.min(...t)), b = new Date(Math.max(...t)), o = { timeZone: 'UTC' }, f = (d, x) => d.toLocaleDateString('en-GB', { ...o, ...x });
    if (f(a, { day: 'numeric', month: 'long', year: 'numeric' }) === f(b, { day: 'numeric', month: 'long', year: 'numeric' })) return f(a, { day: 'numeric', month: 'long', year: 'numeric' });
    if (a.getUTCFullYear() !== b.getUTCFullYear()) return `${f(a, { day: 'numeric', month: 'short', year: 'numeric' })} – ${f(b, { day: 'numeric', month: 'short', year: 'numeric' })}`;
    if (a.getUTCMonth() !== b.getUTCMonth()) return `${f(a, { day: 'numeric', month: 'short' })} – ${f(b, { day: 'numeric', month: 'short', year: 'numeric' })}`;
    return `${a.getUTCDate()}–${f(b, { day: 'numeric', month: 'long', year: 'numeric' })}`; };
  const dayOf = (s, t0) => s.at && t0 ? `Day ${Math.floor(s.at / 864e5) - Math.floor(t0 / 864e5) + 1} · ${new Date(s.at).toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'UTC' })}` : '';
  function build(trip) { // {title, unit, pace, color, shape, stops:[{name,sub,lng,lat,at}], legs:[{mode,path,km,hours}]}
    shape(trip.shape); setKind(trip.map); apple = false; const stops = [], legs = []; let off = 0;
    trip.legs.forEach((l, i) => {
      const xs = [], ys = [], ds = [0], p = l.path; let sh = i ? Math.round(legs[i - 1].xs.at(-1) - mx(p[0])) : 0;
      for (let j = 0; j < p.length; j += 2) { xs.push(mx(p[j]) + sh); ys.push(my(p[j + 1])); if (j) ds.push(ds.at(-1) + Math.hypot(xs.at(-1) - xs.at(-2), ys.at(-1) - ys.at(-2))); }
      const x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys);
      const hill = Array.isArray(l.alt) && l.alt.length === xs.length ? { lo: Math.min(...l.alt), hi: Math.max(...l.alt) } : null;
      if (hill) { let up = 0, ref = l.alt[0]; hill.upTo = l.alt.map(x => { if (x - ref >= 3) { up += x - ref; ref = x; } else if (x < ref) ref = x; return up; }); const f = up ? l.up / up : 0; hill.upTo = hill.upTo.map(x => x * f); }
      legs.push({ ...l, xs, ys, ds, len: ds.at(-1) || 1e-9, x0, x1, y0, y1, kmTotal: l.km, hill: hill && hill.hi - hill.lo >= 15 ? hill : null });
    });
    // photos taken on the way: find the closest point of the leg
    legs.forEach(l => { l.shots = (l.shots || []).map(s => { let x = mx(s.lng), y = my(s.lat), b = 1e9, d = 0; x += Math.round((l.xs[l.xs.length >> 1] - x)); for (let j = 1; j < l.xs.length; j++) { const ax = l.xs[j - 1], ay = l.ys[j - 1], ux = l.xs[j] - ax, uy = l.ys[j] - ay, L = ux * ux + uy * uy, k = L ? cl(((x - ax) * ux + (y - ay) * uy) / L) : 0, q = Math.hypot(ax + k * ux - x, ay + k * uy - y); if (q < b) { b = q; d = l.ds[j - 1] + k * Math.sqrt(L); } } return { ...s, x, y, d }; }).sort((a, b) => a.d - b.d); });
    trip.stops.forEach((s, i) => { const l = legs[Math.max(0, i - 1)], e = i ? l.xs.length - 1 : 0; stops.push({ ...s, x: legs.length ? l.xs[e] : mx(s.lng), y: legs.length ? l.ys[e] : my(s.lat) }); });
    const fit = (x0, x1, y0, y1, a, b) => Math.max((x1 - x0) * a, (y1 - y0) * b * FW / FH);
    // about 190 km across; with Apple Maps detail, close enough to see the streets of a town, and closer still (1 km) on foot
    // or on a bicycle, so a hike or a ride shows the bends of its trail
    const near = detail(), slow = l => l && (l.mode === 'walk' || l.mode === 'cycle'), minW = (y, foot) => (near ? foot ? 1 : 2.4 : 190) / 40075 * Math.cosh(Math.PI * (1 - 2 * y));
    stops.forEach((s, i) => { const n = [legs[i - 1], legs[i]].filter(Boolean).map(l => fit(l.x0, l.x1, l.y0, l.y1, 1, 1)); s.W = cl(.55 * Math.min(...n), minW(s.y, [legs[i - 1], legs[i]].filter(Boolean).every(slow)), .035); });
    legs.forEach((l, i) => { l.W = cl(fit(l.x0, l.x1, l.y0, l.y1, 1.25, 1.5), Math.max(stops[i].W, stops[i + 1].W), .8); l.lift = l.mode === 'plane' ? .16 * l.len : 0; });
    const X0 = Math.min(...legs.map(l => l.x0)), X1 = Math.max(...legs.map(l => l.x1)), Y0 = Math.min(...legs.map(l => l.y0)), Y1 = Math.max(...legs.map(l => l.y1));
    const oW = cl(fit(X0, X1, Y0, Y1, 1.45, 1.75), minW((Y0 + Y1) / 2, legs.every(slow)) * 1.3, 1.05), all = { x: (X0 + X1) / 2, y: (Y0 + Y1) / 2, W: oW, p: .1 };
    // timing
    const pace = trip.speed || { quick: .72, normal: 1, slow: 1.35 }[trip.pace] || 1, dur = legs.map(l => cl(2.7 + 1.05 * Math.log2(1 + l.km / 120), 3, 8.5) * pace), dw = 1.15 * pace;
    const SH = 1.9 * pace, PH = 1.55 * pace, extra = s => s.pics?.length ? .75 + PH * s.pics.length : 0;
    const room = Math.max(80, (trip.len || 0) + 10) - 9 - dw * stops.length - stops.reduce((a, s) => a + extra(s), 0) - legs.reduce((a, l) => a + l.shots.length * SH * .85, 0), sum = dur.reduce((a, b) => a + b, 0), k = sum > room ? Math.max(.45, room / sum) : 1;
    const ph = []; let t = 0; const push = (type, i, d) => { ph.push({ type, i, a: t, b: t += d }); };
    push('intro', 0, 3.4); stops.forEach((s, i) => { push('stop', i, (i ? dw : .6) + extra(s)); if (i < legs.length) push('leg', i, pacing(legs[i], dur[i] * k, SH)); }); push('outro', 0, 5.6);
    const cc = new Set(trip.stops.map(s => s.cc).filter(Boolean));
    const eW = cl(Math.max((X1 - X0) * 1.5, (Y1 - Y0) * 1.45), oW * .9, 1.15), end = { x: all.x, y: all.y + eW * .27, W: eW, p: .1 };
    legs.forEach((l, i) => { const a = ph.find(p => p.type === 'leg' && p.i === i).a; l.shots.forEach(s => s.T = a + s.t); });
    const t0 = stops.find(s => s.at)?.at; if (stops.filter(s => s.at).length > 1) stops.forEach(s => s.day = dayOf(s, t0));
    return { ...trip, dates: range(stops), stats: stats(trip, legs, stops), stops, legs, all, end, PH, SH, mem: {}, ph, dur: t, countries: cc.size, km: legs.reduce((a, l) => a + l.km, 0), arrive: stops.map((s, i) => ph.find(p => p.type === 'stop' && p.i === i).a) };
  }
  const ease = u => ss(.03, .97, u) * .72 + cl((u - .03) / .94) * .28;
  // The vehicle all but stops while a photo is up. This works out, per 1/60 s of video, how far the drive has got.
  function pacing(l, base, SH) {
    const tab = [0], hush = a => 1 - .94 * ss(0, .22, a) * (1 - ss(.76, 1, a)); let m = 0, x = 0, n = 0;
    while ((m < base || n < l.shots.length || (n && x < l.shots[n - 1].t + SH)) && x < 300) {
      while (n < l.shots.length && ease(m / base) * l.len >= l.shots[n].d - l.len * .02 && (!n || x >= l.shots[n - 1].t + SH * .85)) l.shots[n++].t = x;
      let v = 1; for (let j = Math.max(0, n - 2); j < n; j++) { const a = (x - l.shots[j].t) / SH; if (a >= 0 && a < 1) v *= hush(a); } if (n < l.shots.length && ease(m / base) * l.len >= l.shots[n].d - l.len * .02) v = Math.min(v, .06);
      m = Math.min(base, m + v / 60); x += 1 / 60; tab.push(m); }
    l.base = base; l.tab = tab; return x;
  }
  const at = (l, d) => { d = cl(d, 0, l.len); let a = 0, b = l.ds.length - 1; while (b - a > 1) { const m = (a + b) >> 1; if (l.ds[m] <= d) a = m; else b = m; } const u = (d - l.ds[a]) / ((l.ds[b] - l.ds[a]) || 1); return { x: mix(l.xs[a], l.xs[b], u), y: mix(l.ys[a], l.ys[b], u), i: a }; };
  // average position over a short stretch, so the camera glides instead of copying every bend
  const calm = (l, d, h) => { h = Math.min(h, d, l.len - d); if (h <= 0) return at(l, d); let x = 0, y = 0, n = 0; for (let i = -6; i <= 6; i++) { const q = at(l, d + h * i / 6), w = 7 - Math.abs(i); x += q.x * w; y += q.y * w; n += w; } return { x: x / n, y: y / n }; };
  const alt = (l, d) => l.lift * Math.sin(Math.PI * cl(d / l.len));
  const stopCam = s => ({ x: s.x, y: s.y, W: s.W, p: TILT }); // at a stop the camera pushes in and tilts a little, back to this by the time the vehicle leaves
  const zoom = (a, b, u) => { const W = Math.exp(mix(Math.log(a.W), Math.log(b.W), u)), k = Math.abs(a.W - b.W) < 1e-9 ? 1 - u : (W - b.W) / (a.W - b.W); return { x: b.x + (a.x - b.x) * k, y: b.y + (a.y - b.y) * k, W, p: mix(a.p, b.p, u) }; };
  function state(tl, t) {
    const p = tl.ph.find(p => t < p.b) || tl.ph.at(-1); let u = cl((t - p.a) / (p.b - p.a)), cam, d = 0;
    if (p.type === 'leg') { const l = tl.legs[p.i], j = cl((t - p.a) * 60, 0, l.tab.length - 1), a = j | 0; u = mix(l.tab[a], l.tab[Math.min(a + 1, l.tab.length - 1)], j - a) / l.base; }
    if (p.type === 'intro') { // from space: spin, then fall onto the first place
      const s = tl.stops[0], e = u * u * (3 - 2 * u), W0 = FW / (400 * 2 * Math.PI * Math.cos(latOf(s.y))), z = mix(.06 * u, 1, ss(.12, 1, u) * .5 + e * .5), W = Math.exp(mix(Math.log(W0), Math.log(s.W), cl(z))), k = Math.pow(1 - ss(0, .62, u), 1.4);
      cam = { x: s.x - .42 * Math.pow(1 - ss(0, .5, u), 2.2), y: mix(s.y, .5, .35 * k), W, p: TILT * ss(Math.log(.05), Math.log(s.W * .98), Math.log(W)), globe: true }; } // the globe turns about 150 degrees while it is still a globe, so the flat map comes in already facing the first place
    else if (p.type === 'stop') { const s = tl.stops[p.i], T1 = p.b - p.a, x = t - p.a; cam = stopCam(s); const b = Math.sin(Math.PI * u) ** 2; cam.W *= 1 - .16 * b; cam.p = TILT + .12 * b; if (s.pics?.length) cam.y -= cam.W * .44 * ss(0, .75, x) * (1 - ss(T1 - .75, T1, x)); }
    else if (p.type === 'outro') cam = zoom(stopCam(tl.stops.at(-1)), tl.end, ss(0, .4, u));
    else {
      const l = tl.legs[p.i], a = tl.stops[p.i], b = tl.stops[p.i + 1], e = ease(u); d = l.len * e;
      const w = ss(0, .32, u) * (1 - ss(.68, 1, u)), base = mix(Math.log(a.W), Math.log(b.W), ss(.3, .7, u)), W = Math.exp(mix(base, Math.log(l.W), w)), v = calm(l, d, W * .16);
      cam = { x: mix(v.x, (l.x0 + l.x1) / 2, w * .5), y: mix(v.y, (l.y0 + l.y1) / 2, w * .5), W, p: TILT }; cam.y -= alt(l, d) * .5;
    }
    if (cam.globe) return { p, u, cam, d }; const h = cam.W * FH / FW / 2; if (h < .5) cam.y = cl(cam.y, h * .98, 1 - h * .98); else cam.y = mix(cam.y, .46, cl((h - .5) * 6));
    return { p, u, cam, d };
  }

  /* ---------- 2D layer ---------- */
  const F = (w, s, cond = 1) => `${ST.light ? Math.max(300, w - 200) : w} ${s}px ${cond ? ST.head : ST.body}, "Barlow Condensed", "Arial Narrow", system-ui, sans-serif`;
  const fitText = (g, s, w, size, max, min = 30) => { do g.font = F(w, size); while (g.measureText(s).width > max && (size -= 2) > min); return size; };
  const height = (tl, m) => tl.unit === 'mi' ? `${Math.round(m * 3.28084).toLocaleString('en-US')} ft` : `${Math.round(m).toLocaleString('en-US')} m`;
  const dist = (tl, km) => { const v = tl.unit === 'mi' ? km * .621371 : km; return (v < 10 ? v.toFixed(1) : Math.round(v).toLocaleString('en-US')) + ' ' + tl.unit; };
  function track(g, c, l, a, b, lift = true) { // a..b along the leg
    const n = 220, pts = []; const i0 = at(l, a).i, i1 = at(l, b).i, add = d => { const v = at(l, d), q = project(c, v.x, v.y, lift ? alt(l, d) / c.W : 0); if (q) pts.push(q); };
    add(a); if (l.lift || i1 - i0 > n) for (let i = 1; i < n; i++) add(mix(a, b, i / n)); else for (let i = i0 + 1; i <= i1; i++) add(l.ds[i]); add(b);
    g.beginPath(); pts.forEach((q, i) => i ? g.lineTo(q[0], q[1]) : g.moveTo(q[0], q[1]));
  }
  function solid(g, c, l, a, b, color, k = 1) {
    if (l.lift) { track(g, c, l, a, b, false); g.strokeStyle = 'rgba(0,10,20,.28)'; g.lineWidth = 9 * k; g.stroke(); }
    track(g, c, l, a, b); g.strokeStyle = 'rgba(0,16,24,.35)'; g.lineWidth = 21 * k; g.stroke(); g.strokeStyle = '#fff'; g.lineWidth = 15 * k; g.stroke(); g.strokeStyle = color; g.lineWidth = 9 * k; g.stroke();
  }
  const rr = (g, x, y, w, h, r) => { g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r); g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath(); };
  function pin(g, q, color, r = 13) { g.beginPath(); g.arc(q[0], q[1], r + 5, 0, 7); g.fillStyle = '#fff'; g.fill(); g.beginPath(); g.arc(q[0], q[1], r, 0, 7); g.fillStyle = color; g.fill(); }
  const shadowText = (g, s, x, y) => { g.lineJoin = 'round'; g.strokeStyle = 'rgba(0,18,28,.72)'; g.lineWidth = 9; g.strokeText(s, x, y); g.fillStyle = '#fff'; g.fillText(s, x, y); };
  function plate(g, q, s, k, color) { // the big sign at a stop
    if (k <= .01) return; g.save(); g.globalAlpha *= cl(k * 1.4); g.translate(cl(q[0], 330, FW - 330), q[1] - 46 * Z); g.scale(k * Z, k * Z);
    const name = upper(s.name), z = fitText(g, name, 700, 92, 860, 48), w1 = g.measureText(name).width; g.font = F(500, 42); const sub = s.sub || '', w2 = g.measureText(sub).width, w = Math.max(w1, w2) + 84, h = z * .98 + (sub ? 56 : 0) + 38, x = cl(-w / 2, 40 - cl(q[0], 330, FW - 330), FW - 40 - w - cl(q[0], 330, FW - 330));
    const px = q[0] - cl(q[0], 330, FW - 330); g.shadowColor = ST.flat ? 'transparent' : 'rgba(0,14,24,.45)'; g.shadowBlur = 34 * S; g.shadowOffsetY = 10 * S; g.fillStyle = ST.sign[0]; rr(g, x, -h - 24, w, h, ST.flat ? 6 : ST.paper ? 4 : 20); g.fill(); g.shadowColor = 'transparent';
    g.beginPath(); g.moveTo(px - 24, -25); g.lineTo(px + 24, -25); g.lineTo(px, 12); g.fill();
    g.fillStyle = ST.sign[1]; g.textAlign = 'center'; g.textBaseline = 'alphabetic'; g.font = F(700, z); g.fillText(name, x + w / 2, -h - 24 + 16 + z * .82); if (sub) { g.font = F(500, 42); g.fillStyle = ST.sign[2]; g.fillText(sub, x + w / 2, -48); } if (s.day) { g.font = F(600, 38); shadowText(g, upper(s.day), x + w / 2, -h - 24 - 18); } g.restore();
  }
  function names(g, c, list, tl, max = 44, box = [], t = 0) { // small labels: never overlap, glide to a new side, fade in and out
    const jump = Math.abs(t - (tl.mem.t ?? -9)) > .25, r = tl.mem.t === t ? 0 : jump ? 1 : .16; tl.mem.t = t;
    for (const s of list) { const q = project(c, s.x, s.y); s.q = q && q[0] > -20 && q[0] < FW + 20 && q[1] > -20 && q[1] < FH + 20 ? q : null; if (s.q) box.push([q[0] - 20, q[1] - 20, 40, 40]); }
    const seen = new Set(), out = [];
    for (const s of list) { const m = tl.mem[s.i] ||= { a: 0 }; let to = null; g.font = F(600, max);
      const w = g.measureText(s.name).width + 10, h = max * 1.05;
      if (s.q && !seen.has(s.name) && (s.a ?? 1) > .02) { const [x, y] = s.q, O = [[26, -h / 2], [-26 - w, -h / 2], [-w / 2, -26 - h], [-w / 2, 26]], ok = ([p, q]) => { const a = x + p, b = y + q; return a > 24 && a + w < FW - 24 && b > 150 * Z + ST.bars * Z && b + h < FH - 60 - ST.bars * Z && !box.some(k => a < k[0] + k[2] && a + w > k[0] && b < k[1] + k[3] && b + h > k[1]); };
        const n = !jump && m.n !== undefined && ok(O[m.n]) ? m.n : O.findIndex(ok); if (n >= 0) { to = O[n]; m.n = n; box.push([x + to[0], y + to[1], w, h]); seen.add(s.name); } }
      if (to) { if (m.a < .03 || jump) [m.x, m.y] = to; else { m.x = mix(m.x, to[0], r); m.y = mix(m.y, to[1], r); } }
      m.a = mix(m.a, to ? 1 : 0, jump ? 1 : r); if (s.q) out.push([s, m, h]); }
    for (const [s, m, h] of out) { const a = s.a ?? 1; g.globalAlpha = cl((s.pa ?? 1)); pin(g, s.q, tl.color, 11); if (m.a * a > .02) { g.globalAlpha = m.a * a; g.font = F(600, max); g.textBaseline = 'middle'; g.textAlign = 'left'; shadowText(g, s.name, s.q[0] + m.x + 5, s.q[1] + m.y + h / 2); } g.globalAlpha = 1; }
  }
  // a photo is { load(): Promise, get(): image or null }, so only the ones near the playhead sit in memory
  const soon = (tl, p, t) => p.type === 'leg' ? tl.legs[p.i].shots.filter(s => t > s.T - .4 && t < s.T + tl.SH).map(s => s.pic) : (p.type === 'stop' && tl.stops[p.i].pics || []).filter((_, i) => t > p.a + .3 + (i - 1) * tl.PH);
  // a photo from the road: a print beside the spot, tied to it by a line; it leaves a small round picture behind
  function roadBox(q) { const up = q[1] > yt(800); return { x: cl(q[0], 350 * Z, FW - 350 * Z), y: cl(q[1] + (up ? -430 : 430) * Z, yt(470), FH - 840 * Z) }; }
  function roadShot(g, q, s, a) { // a: 0..1 through its time on screen
    const im = s.pic.get(); if (!im) return void s.pic.load(); const o = ss(.8, 1, a), f = ss(0, .24, a) * (1 - o), k = mix(.08, 1, f), b = roadBox(q), ar = im.width / im.height, w = Math.min(600, 600 * ar) * Z, h = w / ar, x = mix(q[0], b.x, f), y = mix(q[1], b.y, f);
    g.save(); g.globalAlpha = f; g.beginPath(); g.moveTo(q[0], q[1]); g.lineTo(x, y); g.strokeStyle = 'rgba(0,16,24,.35)'; g.lineWidth = 12; g.stroke(); g.strokeStyle = '#fff'; g.lineWidth = 6; g.stroke(); g.globalAlpha = cl(a / .06) * (1 - ss(.94, 1, a));
    g.translate(x, y); g.rotate((s.d * 1e5 | 0) % 2 ? .035 * f : -.035 * f); g.scale(k, k); g.shadowColor = 'rgba(0,10,20,.5)'; g.shadowBlur = 40 * S; g.shadowOffsetY = 14 * S; g.fillStyle = '#fff'; g.fillRect(-w / 2 - 18, -h / 2 - 18, w + 36, h + 36); g.shadowColor = 'transparent'; const z = 1 + .04 * a; g.drawImage(im, im.width * (1 - 1 / z) / 2, im.height * (1 - 1 / z) / 2, im.width / z, im.height / z, -w / 2, -h / 2, w, h); g.restore();
  }
  function marks(g, c, tl, t, r = 27) { for (const l of tl.legs) for (const s of l.shots) { const k = ss(s.T + tl.SH * .84, s.T + tl.SH, t); if (!k) continue; const q = project(c, s.x, s.y); if (!q || q[0] < -40 || q[0] > FW + 40 || q[1] < -40 || q[1] > FH + 40) continue;
    g.save(); g.globalAlpha = k; g.beginPath(); g.arc(q[0], q[1], (r + 5) * k, 0, 7); g.fillStyle = '#fff'; g.fill(); g.beginPath(); g.arc(q[0], q[1], r * k, 0, 7); g.clip(); g.drawImage(s.pic.thumb, q[0] - r, q[1] - r, r * 2, r * 2); g.restore(); } }
  // How the photos at a place come and go. "stack" is the first one: prints fly out of the pin, stack up, then slip back into it.
  const REVEALS = ['stack', 'fade', 'slide', 'flip', 'drop', 'circle', 'collage'];
  // Collage cells for 2 to 5 photos, as [x, y, width, height] in a box 880 x 860 (on the tall frame)
  const CELLS = [null, null, [[0, 0, 1, .5], [0, .5, 1, .5]], [[0, 0, 1, .56], [0, .56, .5, .44], [.5, .56, .5, .44]], [[0, 0, .5, .5], [.5, 0, .5, .5], [0, .5, .5, .5], [.5, .5, .5, .5]],
    [[0, 0, .5, .5], [.5, 0, .5, .5], [0, .5, 1 / 3, .5], [1 / 3, .5, 1 / 3, .5], [2 / 3, .5, 1 / 3, .5]]];
  function collage(g, q, x, out, PH, pics) { // the photos fly out of the pin one by one into a layout that fills, then all slip back into it
    const n = Math.min(pics.length, 5), BW = 880 * Z, BH = 860 * Z, X = FW / 2, Y = yt(600), gap = 9 * Z, o3 = out * out;
    pics.slice(0, 5).forEach((ph, i) => { const a = x - .5 - i * PH; if (a <= 0) return; const im = ph.get(); if (!im) return void ph.load();
      let [cx0, cy0, cw, chh] = n < 2 ? [0, 0, 1, 1] : CELLS[n][i], w = cw * BW - 2 * gap, h = chh * BH - 2 * gap;
      if (n < 2) { const ar = im.width / im.height; w = Math.min(800 * Z, 860 * Z * ar); h = w / ar; }
      const tx = X - BW / 2 + (cx0 + cw / 2) * BW, ty = Y - BH / 2 + (cy0 + chh / 2) * BH, e = ss(0, .62, a), f = e * (1 - o3), k = mix(.15, 1, e) * mix(1, .1, o3), rot = [-.012, .01, .008, -.01, .014][i] * f + (1 - e) * (i % 2 ? -.3 : .3);
      g.save(); g.globalAlpha = cl(a / .22) * (1 - ss(.8, 1, out)); g.translate(mix(q[0], tx, f), mix(q[1], ty, f)); g.rotate(rot); g.scale(k, k);
      const b = 12 * Z; g.shadowColor = 'rgba(0,10,20,.45)'; g.shadowBlur = 30 * S; g.shadowOffsetY = 10 * S; g.fillStyle = ST.frame || '#fff'; g.fillRect(-w / 2 - b, -h / 2 - b, w + 2 * b, h + 2 * b); g.shadowColor = 'transparent';
      const z = 1 + .05 * a / (PH * n + 1), car = w / h, iar = im.width / im.height, sw = (iar > car ? im.height * car : im.width) / z, sh = (iar > car ? im.height : im.width / car) / z; // cover the cell, slowly closing in
      g.drawImage(im, (im.width - sw) / 2, (im.height - sh) / 2, sw, sh, -w / 2, -h / 2, w, h);
      if (ph.caption) { const fz = Math.round((ST.paper ? 44 : 36) * Z); g.font = `${ST.paper ? 400 : 600} ${fz}px ${ST.cap}, "Barlow Condensed", cursive`; const tw = Math.min(g.measureText(ph.caption).width, w - 40 * Z); g.fillStyle = 'rgba(255,255,255,.92)'; g.fillRect(-tw / 2 - 16 * Z, h / 2 - fz - 30 * Z, tw + 32 * Z, fz + 18 * Z); g.fillStyle = ST.ink; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(ph.caption, 0, h / 2 - fz / 2 - 21 * Z, w - 40 * Z); }
      if (ph.credit) credit(g, ph.credit, w, h); g.restore(); });
  }
  function print(g, ph, im, w, h, cap, z, dim) { // one print centred on the origin: paper, the picture slowly closing in, caption, credit
    g.shadowColor = 'rgba(0,10,20,.5)'; g.shadowBlur = 46 * S; g.shadowOffsetY = 16 * S; g.fillStyle = ST.frame || '#fff'; g.fillRect(-w / 2 - 22, -h / 2 - 22, w + 44, h + 44 + cap); g.shadowColor = 'transparent';
    if (cap && ph.caption) { g.fillStyle = ST.ink; g.textAlign = 'center'; g.textBaseline = 'middle'; let f = (ST.paper ? 60 : 50) * Z; do g.font = `${ST.paper ? 400 : 600} ${f}px ${ST.cap}, "Barlow Condensed", cursive`; while (g.measureText(ph.caption).width > w - 20 && (f -= 2) > 26); g.fillText(ph.caption, 0, h / 2 + 22 + cap / 2 - 8); }
    const sw = im.width / z, sh = im.height / z; g.drawImage(im, (im.width - sw) / 2, (im.height - sh) / 2, sw, sh, -w / 2, -h / 2, w, h); if (ph.credit) credit(g, ph.credit, w, h); if (dim > .002) { g.fillStyle = `rgba(2,20,34,${dim})`; g.fillRect(-w / 2, -h / 2, w, h); }
  }
  function photos(g, c, s, x, T1, PH, how) { // x: seconds into the stay, T1: the stay's length
    const q = project(c, s.x, s.y) || [FW / 2, yb(1330)], out = ss(T1 - .7, T1 - .12, x), o3 = out * out, n = s.pics.length, X = FW / 2, Y = yt(640);
    if (how === 'collage') return collage(g, q, x, out, PH, s.pics);
    s.pics.forEach((ph, i) => { const a = x - .5 - i * PH; if (a <= 0) return; const im = ph.get(); if (!im) return void ph.load();
      const nx = i < n - 1 ? a - PH : -1, last = i === n - 1, ar = im.width / im.height, w = Math.min(800, 860 * ar) * Z, h = w / ar, cap = ph.caption ? 96 * Z : 0, z = 1 + .035 * a / (PH + 1);
      g.save();
      if (how === 'fade') { // a slow cross-fade, the picture drifting closer the whole time
        const gone = ss(.15, .55, nx); if (gone >= 1) return void g.restore(); const e = ss(0, .55, a), k = mix(.94, 1, e) * mix(1, 1.06, out);
        g.globalAlpha = e * (1 - gone) * (1 - out); g.translate(X, Y - cap / 2); g.scale(k, k); print(g, ph, im, w, h, cap, 1 + .1 * a / (PH + 1), 0);
      } else if (how === 'slide') { // swiped in from the right like a story, swiped away to the left
        const off = ss(0, .55, nx); if (off >= 1) return void g.restore(); const e = back(a / .6), dx = X + w / 2 + 80 * Z, o = ss(0, 1, out);
        g.globalAlpha = cl(a / .12); g.translate(X + (1 - e) * dx - (off + o) * dx, Y - cap / 2); g.rotate((1 - cl(e)) * .07 - (off + o) * .07); print(g, ph, im, w, h, cap, z, 0);
      } else if (how === 'flip') { // the print turns over to show the next one
        const t0 = i ? .3 : 0, sx = Math.min(ss(t0, t0 + (i ? .3 : .45), a), last ? 1 - ss(0, 1, out) : 1 - ss(0, .3, nx)); if (sx <= .004 || (!last && nx >= .3)) return void g.restore();
        const m = i ? 0 : 1 - ss(0, .45, a), k = mix(1, .55, Math.max(m, out)); g.translate(mix(X, q[0], Math.max(m, out)), mix(Y - cap / 2, q[1], Math.max(m, out))); g.scale(k * sx, k * mix(1, 1.08, 1 - sx)); print(g, ph, im, w, h, cap, z, .55 * (1 - sx));
      } else if (how === 'drop') { // instant prints dropped from above onto a loose pile, which slides away at the end
        const j = [[-.07, 0, 0], [.06, 26, -18], [-.035, -22, 14], [.085, 14, 22], [-.05, -16, -20]][i % 5], e = cl(a / .6), y = mix(-h - 200 * Z, Y + j[2] * Z, back(e)) + o3 * (FH + h), pc = (ph.caption ? 96 : 80) * Z;
        g.globalAlpha = cl(a / .1); g.translate(X + j[1] * Z, y - pc / 2); g.rotate(j[0] + (1 - e) * (i % 2 ? -.25 : .25) + o3 * (i % 2 ? .35 : -.35)); print(g, ph, im, w, h, pc, z, last ? 0 : .28 * ss(0, .5, nx));
      } else if (how === 'circle') { // opens as a circle that grows out of the pin (the next ones from the middle), and the last closes back into the pin
        if (nx >= .6) return void g.restore(); const e = ss(0, .6, a), f = e * (1 - out), r = (Math.hypot(w + 44, h + 44 + cap) / 2 + 6) * f, o0 = i && !last ? [X, Y] : i ? (out ? q : [X, Y]) : q, cx = mix(o0[0], X, f), cy = mix(o0[1], Y, f);
        if (r < 1) return void g.restore(); g.save(); g.beginPath(); g.arc(cx, cy, r, 0, 7); g.clip(); g.translate(X, Y - cap / 2); print(g, ph, im, w, h, cap, z, 0); g.restore();
        const ring = Math.max(cl((1 - e) * 5), cl(out * 5)); if (ring > .01) { g.globalAlpha = ring; g.beginPath(); g.arc(cx, cy, r, 0, 7); g.strokeStyle = '#fff'; g.lineWidth = 10 * Z; g.shadowColor = 'rgba(0,10,20,.45)'; g.shadowBlur = 18 * S; g.stroke(); }
      } else { // stack
        const e = ss(0, .62, a), k = mix(.12, 1, e) * mix(1, .1, o3), f = e * (1 - o3), rot = [-.055, .04, -.02][i % 3] * f + (1 - e) * (i % 2 ? -.3 : .3);
        const cx = mix(q[0], X + [0, 14, -12][i % 3], f), cy = mix(q[1], Y + [0, 10, -8][i % 3], f), dim = last ? 0 : .28 * ss(0, .5, x - .5 - (i + 1) * PH);
        g.globalAlpha = cl(a / .22) * (1 - ss(.8, 1, out)); g.translate(cx, cy - cap / 2); g.rotate(rot); g.scale(k, k); print(g, ph, im, w, h, cap, z, dim);
      }
      g.restore(); });
  }
  function credit(g, text, w, h) { // the photographer and licence, small along the bottom of the print
    g.save(); g.font = '500 22px Barlow, sans-serif'; g.textAlign = 'right'; g.textBaseline = 'bottom'; const tw = Math.min(g.measureText(text).width, w - 24);
    g.fillStyle = 'rgba(0,12,20,.55)'; g.fillRect(w / 2 - tw - 20, h / 2 - 34, tw + 20, 34); g.fillStyle = '#fff'; g.fillText(text, w / 2 - 10, h / 2 - 6, w - 34); g.restore(); }
  // The traveller's own photo, set in the app's Settings: a round badge that rides above the vehicle.
  let face = null;
  function avatar(url) { if (!url) { face = null; api.onload?.(); return; } const im = new Image(); im.onload = () => { face = im; api.onload?.(); }; im.src = url; }
  const lift = (l, k) => Vehicles.size[l.mode] * .42 * k + 74; // from the vehicle to the badge's centre
  function badge(g, c, l, d, k, t, color) { // a ring in the route's colour, on a dotted line down to the vehicle
    if (!face || k <= .01) return; const v = at(l, d), q = project(c, v.x, v.y, alt(l, d) / c.W); if (!q) return; const s = Math.min(face.width, face.height);
    const r = 58 * (.7 + .3 * cl(k)), y = q[1] - lift(l, k) - 18 + 4 * Math.sin(t * 2.4), foot = q[1] - Vehicles.size[l.mode] * .2 * k;
    g.save(); g.globalAlpha = cl(k * 1.6); g.setLineDash([3, 11]); g.lineCap = 'round'; g.strokeStyle = 'rgba(255,255,255,.9)'; g.lineWidth = 5; g.beginPath(); g.moveTo(q[0], y + r + 12); g.lineTo(q[0], foot); g.stroke(); g.setLineDash([]);
    g.translate(q[0], y); g.shadowColor = color; g.shadowBlur = 34 * S; g.beginPath(); g.arc(0, 0, r + 12, 0, 7); g.fillStyle = color; g.fill(); g.shadowColor = 'transparent';
    g.beginPath(); g.arc(0, 0, r + 4, 0, 7); g.fillStyle = '#fff'; g.fill(); g.beginPath(); g.arc(0, 0, r, 0, 7); g.clip(); g.drawImage(face, (face.width - s) / 2, (face.height - s) / 2, s, s, -r, -r, 2 * r, 2 * r); g.restore();
  }
  function vehicle(g, c, l, d, k, t) {
    if (k <= .01) return; g.save(); g.globalAlpha = cl(k * 1.6); vehicle1(g, c, l, d, k, t); g.restore();
  }
  function vehicle1(g, c, l, d, k, t) { const px = Vehicles.size[l.mode] * k, un = l.mode === 'train' ? 4 : 2.2, view = px * un; // units of the vehicle scene in its frame
    if (vcam.right !== un / 2) { for (const [o, h] of [[vcam, un / 2], [sun.shadow.camera, un * .64]]) { o.left = o.bottom = -h; o.right = o.top = h; o.updateProjectionMatrix(); } }
    const scr = e => { const v = at(l, e); return project(c, v.x, v.y, alt(l, e) / c.W); }, step = c.W * (l.mode === 'train' ? .075 : .035);
    const here = scr(d), ang = e => { let dx = 0, dy = 0; for (const m of [.5, 1, 1.7, 2.4]) { const a = scr(Math.max(0, e - step * m)), b = scr(Math.min(l.len, e + step * m)); if (!a || !b) continue; const n = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1; dx += (b[0] - a[0]) / n; dy -= (b[1] - a[1]) / n; } return Math.atan2(dy / Math.cos(VT), dx); };
    if (!here) return; const box = Math.round(cl(view * S, 40, Math.min(gl.width, gl.height))); rig.clear();
    const put = (m, e, gap = 0) => { const h = ang(e); m.rotation.z = h; m.position.set(0, 0, 0); if (e !== d || gap) { const q = scr(Math.max(0, e)); m.position.set((q[0] - here[0]) / px, -(q[1] - here[1]) / px / Math.cos(VT), 0); if (gap) { m.position.x -= Math.cos(h) * gap; m.position.y -= Math.sin(h) * gap; } } rig.add(m); return m; };
    if (l.mode === 'train') { // coaches follow the engine like links of a chain, with a gentle bend at most
      const f = .6 * px / FW * c.W; let h = ang(d), x = 0, y = 0; const e0 = Vehicles.get('engine'); e0.rotation.z = h; e0.position.set(0, 0, 0); rig.add(e0);
      for (let i = 1; i < 3; i++) { let k = ang(Math.max(0, d - i * f)) - h; k = Math.atan2(Math.sin(k), Math.cos(k)); const n = h + cl(k, -.5, .5) * ss(0, 2 * f, d); x -= .3 * (Math.cos(h) + Math.cos(n)); y -= .3 * (Math.sin(h) + Math.sin(n)); h = n; const o = Vehicles.get('coach', i); o.rotation.z = h; o.position.set(x, y, 0); rig.add(o); } }
    else { const m = put(Vehicles.get(l.mode), d); if (l.mode === 'walk') m.step(t * 9); if (l.mode === 'ship') m.position.z = 0; if (l.mode === 'plane') m.rotation.x = 0; if (l.mode === 'car' || l.mode === 'bus' || l.mode === 'bike' || l.mode === 'scooter' || l.mode === 'cycle') m.position.z = Math.abs(Math.sin(t * 17)) * .006; }
    const shoot = (x, y, s = 1) => { ren.setViewport(0, 0, box, box); ren.setScissor(0, 0, box, box); ren.setScissorTest(true); ren.setClearColor(0, 0); ren.clear(); ren.render(vs, vcam); const e = 2, f = view * s / box; g.drawImage(gl, e, gl.height - box + e, box - 2 * e, box - 2 * e, x - view * s / 2 + e * f, y - view * s / 2 + e * f, view * s - 2 * e * f, view * s - 2 * e * f); }; // inset, so the frame's edge never picks up map pixels
    if (l.mode === 'plane') { const v = at(l, d), q = project(c, v.x, v.y); floor.visible = false; vs.overrideMaterial = dark; if (q) shoot(q[0] + 14, q[1] + 26, .8); vs.overrideMaterial = null; shoot(here[0], here[1], 1 + .12 * Math.sin(Math.PI * d / l.len)); floor.visible = true; }
    else shoot(here[0], here[1] - (l.mode === 'walk' ? 0 : 6 * k));
  }
  function hud(g, tl, l, p, u, d) {
    const k = ss(.02, .12, u) * (1 - ss(.9, .99, u)); if (!k) return; const a = tl.stops[p.i].name, b = tl.stops[p.i + 1].name;
    g.save(); g.globalAlpha = k; g.translate(FW / 2, (1 - k) * 30); g.scale(Z, Z); const Y = v => (yb(v) - FH / 2) / Z + FH / 2 / Z; g.textAlign = 'center'; g.textBaseline = 'alphabetic'; const s = `${a} → ${b}`; fitText(g, s, 600, 54, 900, 34); shadowText(g, s, 0, Y(1462));
    const h = l.hill, j = h ? at(l, d).i : 0; g.font = F(700, 132); shadowText(g, dist(tl, l.km * d / l.len), 0, Y(1586)); g.font = F(500, 46); shadowText(g, (tl.kind === 'hike' && l.mode === 'walk' ? 'hiking' : VERB[l.mode]) + (h ? `   ·   ↑ ${height(tl, h.upTo[j])}` : ''), 0, Y(1646));
    if (h) profile(g, tl, l, d, Y(1300), Y(1400)); g.restore();
  }
  // The journey's heights as a small hill-shaped chart over the sign, the part done so far brighter, with a dot and the
  // height where the vehicle is now. Only for journeys recorded with altitudes that go up or down 15 m or more.
  // A hike's or a ride's end card: the whole route's heights, drawn left to right as it fills in (k from 0 to 1), a dot at
  // each place, and the highest point marked.
  function trail(g, tl, top, bottom, k) {
    const W = 760, pts = []; let off = 0; const L = tl.legs.reduce((a, l) => a + l.len, 0);
    tl.legs.forEach(l => { if (l.alt?.length === l.ds.length) l.alt.forEach((a, j) => pts.push([off + l.ds[j], a])); else pts.push([off, NaN], [off + l.len, NaN]); off += l.len; });
    const ok = pts.filter(p => Number.isFinite(p[1])), lo = Math.min(...ok.map(p => p[1])), hi = Math.max(...ok.map(p => p[1])); if (!ok.length || hi - lo < 15) return;
    const X = x => -W / 2 + W * x / L, H = a => bottom - (bottom - top) * (a - lo) / (hi - lo), top1 = ok.reduce((a, p) => p[1] > a[1] ? p : a);
    g.save(); g.beginPath(); g.rect(-W / 2 - 20, top - 80, (W + 40) * k, bottom - top + 100); g.clip();
    g.beginPath(); g.moveTo(X(ok[0][0]), bottom); ok.forEach(p => g.lineTo(X(p[0]), H(p[1]))); g.lineTo(X(ok.at(-1)[0]), bottom); g.closePath(); g.fillStyle = 'rgba(255,255,255,.22)'; g.fill();
    g.beginPath(); ok.forEach(p => g.lineTo(X(p[0]), H(p[1]))); g.lineJoin = 'round'; g.strokeStyle = '#fff'; g.lineWidth = 4; g.stroke();
    off = 0; [0, ...tl.legs.map(l => off += l.len)].forEach(x => { const near = ok.reduce((a, p) => Math.abs(p[0] - x) < Math.abs(a[0] - x) ? p : a); g.beginPath(); g.arc(X(x), H(near[1]), 9, 0, 2 * Math.PI); g.fillStyle = tl.color || '#fff'; g.fill(); g.lineWidth = 3; g.strokeStyle = '#fff'; g.stroke(); });
    g.font = F(600, 36); g.textAlign = 'center'; g.fillStyle = '#fff'; g.fillText(`▲ ${height(tl, top1[1])}`, cl(X(top1[0]), -W / 2 + 80, W / 2 - 80), H(top1[1]) - 20); g.restore();
  }
  function profile(g, tl, l, d, top, bottom) {
    const h = l.hill, W = 640, X = j => -W / 2 + W * l.ds[j] / l.len, H = a => bottom - (bottom - top) * (a - h.lo) / (h.hi - h.lo), n = l.alt.length, here = -W / 2 + W * d / l.len;
    const v = at(l, d), a = mix(l.alt[v.i], l.alt[Math.min(v.i + 1, n - 1)], (d - l.ds[v.i]) / ((l.ds[Math.min(v.i + 1, n - 1)] - l.ds[v.i]) || 1)), shape = () => { g.beginPath(); g.moveTo(X(0), bottom); for (let j = 0; j < n; j++) g.lineTo(X(j), H(l.alt[j])); g.lineTo(X(n - 1), bottom); g.closePath(); };
    g.save(); shape(); g.fillStyle = 'rgba(0,18,28,.5)'; g.fill(); g.save(); g.beginPath(); g.rect(-W / 2, top - 10, here + W / 2, bottom - top + 10); g.clip(); shape(); g.fillStyle = 'rgba(255,255,255,.55)'; g.fill(); g.restore();
    g.beginPath(); for (let j = 0; j < n; j++) g.lineTo(X(j), H(l.alt[j])); g.lineJoin = 'round'; g.strokeStyle = '#fff'; g.lineWidth = 4; g.stroke();
    g.beginPath(); g.arc(here, H(a), 11, 0, 2 * Math.PI); g.fillStyle = tl.color || '#fff'; g.fill(); g.lineWidth = 4; g.strokeStyle = '#fff'; g.stroke();
    g.font = F(600, 40); g.textAlign = cl(here, -W / 2 + 90, W / 2 - 90) === here ? 'center' : here < 0 ? 'left' : 'right'; shadowText(g, height(tl, a), g.textAlign === 'center' ? here : here < 0 ? here - 10 : here + 10, H(a) - 24); g.restore();
  }
  const lines = (g, s, max, n) => { const w = s.split(/\s+/), o = ['']; for (const x of w) { const c = (o.at(-1) + ' ' + x).trim(); if (g.measureText(c).width > max && o.at(-1) && o.length < n) o.push(x); else o[o.length - 1] = c; } return o; };
  function titleCard(g, tl, k) {
    if (k <= 0) return; g.save(); g.globalAlpha = k; const gr = g.createLinearGradient(0, 0, 0, yt(820)); gr.addColorStop(0, 'rgba(2,14,28,.72)'); gr.addColorStop(.6, 'rgba(2,14,28,.5)'); gr.addColorStop(1, 'rgba(2,14,28,0)'); g.fillStyle = gr; g.fillRect(0, 0, FW, yt(820)); g.translate(FW / 2, 0); g.scale(Z, Z);
    g.textAlign = 'center'; g.textBaseline = 'alphabetic'; g.fillStyle = '#fff'; let z = 150, L; do { g.font = F(700, z); L = lines(g, upper(tl.title), 900, 3); } while ((L.length > 2 && z > 104 || L.some(s => g.measureText(s).width > 940)) && (z -= 6) > 50);
    const y = 372 - (L.length - 1) * z * .47; L.forEach((s, i) => g.fillText(s, 0, y + i * z * .95 + z * .3)); const a = `${tl.stops[0].name} to ${tl.stops.at(-1).name}`; g.font = F(500, 56); g.fillText(tl.stops[0].name !== tl.stops.at(-1).name && a.length < 38 ? a : `${tl.legs.length} ${tl.legs.length === 1 ? 'journey' : 'journeys'}`, 0, y + (L.length - 1) * z * .95 + z * .3 + 84); if (tl.dates) { g.font = F(500, 44); g.globalAlpha = k * .85; g.fillText(upper(tl.dates), 0, y + (L.length - 1) * z * .95 + z * .3 + 146); } g.restore();
  }
  function endCard(g, tl, u) {
    const k = ss(.34, .48, u); if (!k) return; g.save(); g.globalAlpha = k; const top = yb(880), gr = g.createLinearGradient(0, top, 0, FH); gr.addColorStop(0, 'rgba(2,20,34,0)'); gr.addColorStop(.36, 'rgba(2,20,34,.82)'); gr.addColorStop(1, 'rgba(2,20,34,.95)'); g.fillStyle = gr; g.fillRect(0, top, FW, FH - top);
    g.translate(FW / 2, (1 - k) * 40 + FH); g.scale(Z, Z); const Y = v => v - 1920; g.textAlign = 'center'; g.textBaseline = 'alphabetic'; g.fillStyle = '#fff';
    let fl = tl.stats?.ccs?.map(c => flags.get(c)) || [];
    if (fl.some(Boolean) && fl.every(f => f !== undefined)) { fl = fl.filter(Boolean); const h = 64, gap = 20, w = fl.map(im => im.width * h / im.height), all = w.reduce((a, b) => a + b, 0) + gap * (fl.length - 1); let x = -all / 2; fl.forEach((im, i) => { g.drawImage(im, x, Y(1170) - h * .86, w[i], h); x += w[i] + gap; }); }
    else if (tl.stats?.flags) { g.font = `64px "Apple Color Emoji", system-ui`; g.fillText(tl.stats.flags, 0, Y(1170)); }
    fitText(g, upper(tl.title), 600, 74, 920, 40); g.fillText(upper(tl.title), 0, Y(1262));
    const n = tl.km * ss(.38, .66, u); fitText(g, dist(tl, tl.km), 700, 220, 960); g.fillText(dist(tl, n), 0, Y(1460));
    const pl = (n, a, b = a + 's') => `${n} ${n === 1 ? a : b}`, places = tl.stops.filter((s, i) => !tl.stops.slice(0, i).some(o => o.name === s.name && Math.hypot(o.lng - s.lng, o.lat - s.lat) < .001)).length, bits = [pl(places, 'place'), pl(tl.legs.length, 'journey')]; if (tl.countries > 1) bits.splice(1, 0, pl(tl.countries, 'country', 'countries')); g.font = F(500, 58); g.fillText(bits.join('   ·   '), 0, Y(1552));
    const line = [tl.dates, tl.stats?.line].filter(Boolean).join('   ·   '); if (line) { g.globalAlpha = k * ss(.5, .62, u); fitText(g, line, 500, 42, 960, 26); g.fillText(line, 0, Y(1628)); g.globalAlpha = k; }
    if (tl.kind && tl.legs.some(l => l.hill)) trail(g, tl, Y(1010), Y(1110), ss(.4, .7, u));
    g.font = F(500, 32); g.fillStyle = 'rgba(255,255,255,.75)'; g.fillText(styled() ? 'Map: Apple Maps' : apple ? 'Satellite map: NASA Earth Observatory, Blue Marble; Apple Maps' : 'Satellite map: NASA Earth Observatory, Blue Marble', 0, Y(1720)); g.restore();
  }


  function draw(cv, tl, t) { // returns how many map tiles were still loading
    if (!have || lost) return 1; look(tl.style); const g = cv.getContext('2d'), { p, u, cam: c, d } = state(tl, t), G = globeA(c); let miss = 0; if (G < 1) miss = drawMap(c, cv.width); else { ren.setViewport(0, 0, gl.width, gl.height); ren.setScissorTest(false); ren.setClearColor('#0d2c52', 1); ren.clear(); } if (G > 0) miss += drawGlobe(c, G);
    g.setTransform(1, 0, 0, 1, 0, 0); g.globalAlpha = 1; g.drawImage(gl, 0, 0); g.setTransform(S, 0, 0, S, 0, 0); g.lineCap = g.lineJoin = 'round';
    if (!G) for (const [y, d] of [[0, 1], [1, -1]]) { // fade out where the map ends near the poles
      const a = project(c, c.x, y), b = project(c, c.x, y + d * .13); if (!a || !b || a[1] * d < -FH * (d < 0) - 1) continue;
      const h = g.createLinearGradient(0, a[1], 0, b[1]); h.addColorStop(0, '#0d2c52'); h.addColorStop(.12, '#0d2c52'); h.addColorStop(1, 'rgba(13,44,82,0)'); g.fillStyle = h; g.fillRect(0, Math.min(a[1] - 3 * d, b[1]), FW, Math.abs(b[1] - a[1]) + 3); }
    if (c.p > .2) { const h = g.createLinearGradient(0, 0, 0, yt(620)); h.addColorStop(0, `rgba(190,220,240,${.42 * ss(.2, .6, c.p)})`); h.addColorStop(1, 'rgba(190,220,240,0)'); g.fillStyle = h; g.fillRect(0, 0, FW, yt(620)); }
    if (p.type === 'leg') { const k = ss(0, .1, u) * (1 - ss(.92, 1, u)); if (k) { const y0 = yb(1250), h = g.createLinearGradient(0, y0, 0, FH); h.addColorStop(0, 'rgba(2,20,34,0)'); h.addColorStop(1, `rgba(2,20,34,${.72 * k})`); g.fillStyle = h; g.fillRect(0, y0, FW, FH - y0); } }
    const cur = p.type === 'leg' ? p.i : p.type === 'stop' ? p.i - 1 : p.type === 'outro' ? tl.legs.length : -1;
    tl.legs.forEach((l, i) => { if (i < cur || (p.type === 'stop' && i === cur)) solid(g, c, l, 0, l.len, tl.color, p.type === 'outro' ? mix(1, .72, ss(0, .4, u)) : 1); });
    if (p.type === 'leg') { const l = tl.legs[p.i]; g.setLineDash([2, 24]); track(g, c, l, d, l.len); g.strokeStyle = `rgba(255,255,255,${.8 * ss(0, .09, u)})`; g.lineWidth = 8; g.stroke(); g.setLineDash([]); if (d > 0) solid(g, c, l, 0, d, tl.color); }
    if (p.type === 'intro' && G > .02) { // the whole route sketches itself on the globe
      const k = G * (1 - ss(.42, .62, u)); g.globalAlpha = k; tl.legs.forEach((l, i) => { const f = ss(.02, .4, u) * tl.legs.length - i; if (f <= 0) return; const e = l.len * cl(f); g.beginPath(); let on = false; for (let j = 0; j <= 90; j++) { const v = at(l, e * j / 90), q = onGlobe(c, v.x, v.y); if (q) on ? g.lineTo(q[0], q[1]) : g.moveTo(q[0], q[1]); on = !!q; } g.strokeStyle = '#fff'; g.lineWidth = 12; g.stroke(); g.strokeStyle = tl.color; g.lineWidth = 7; g.stroke(); }); g.globalAlpha = 1; }
    if (p.type === 'intro') titleCard(g, tl, 1 - ss(.44, .6, u));
    if (p.type !== 'intro') marks(g, c, tl, t, p.type === 'outro' ? mix(27, 21, ss(0, .4, u)) : 27);
    const live = p.type === 'leg' ? tl.legs[p.i].shots.filter(s => t >= s.T && t < s.T + tl.SH).map(s => ({ s, q: project(c, s.x, s.y), a: (t - s.T) / tl.SH })).filter(o => o.q) : [];
    const seg = tl.stops.map((s, i) => tl.ph.find(q => q.type === 'stop' && q.i === i));
    const shown = tl.stops.map((s, i) => { const k = back((t - seg[i].a + (i ? .3 : .45)) / .5) * (1 - ss(0, .4, t - seg[i].b)); return { ...s, i, k, a: 1 - cl(k * 1.6) }; });
    if (p.type === 'leg' || p.type === 'stop') { const leg = p.type === 'leg', near = shown.filter(s => s.k > .01 && Math.abs(s.i - p.i) < 2), busy = [];
      if (leg) { const l = tl.legs[p.i], v = at(l, d), q = project(c, v.x, v.y, alt(l, d) / c.W), n = shown[p.i + 1]; busy.push([FW / 2 - 430 * Z, yb(1400), 860 * Z, 270 * Z]); live.forEach(({ q }) => { const b = roadBox(q); busy.push([b.x - 330 * Z, b.y - 330 * Z, 660 * Z, 660 * Z]); }); if (q) { busy.push([q[0] - 105, q[1] - 90, 210, 160]); if (face && tl.face) busy.push([q[0] - 75, q[1] - lift(l, 1) - 95, 150, 150]); for (const s of shown) { const o = project(c, s.x, s.y); if (o) s.a *= ss(110, 230, Math.hypot(o[0] - q[0], o[1] - q[1])); } } n.pa = ss(0, .09, u); n.a = Math.min(n.a, n.pa); }
      if (!leg && tl.stops[p.i].pics?.length) busy.push([FW / 2 - 450 * Z, yt(160), 900 * Z, 960 * Z]);
      names(g, c, shown.filter(s => s.i <= p.i + (leg ? 1 : 0)).reverse(), tl, 44, busy, t); near.forEach(s => s.q && pin(g, s.q, tl.color, 11 + 4 * cl(s.k)));
      const ride = leg ? [tl.legs[p.i], d, ss(0, .5, u * tl.legs[p.i].base)] : p.i ? [tl.legs[p.i - 1], tl.legs[p.i - 1].len, 1 - ss(0, .45, t - p.a)] : null; if (ride) { vehicle(g, c, ...ride, t); if (tl.face) badge(g, c, ...ride, t, tl.color); }
      near.forEach(s => s.q && plate(g, s.q, s, s.k, tl.color)); live.forEach(({ s, q, a }) => { pin(g, q, '#0c2b30', 9 * cl(a * 8) * cl((1 - a) * 8)); roadShot(g, q, s, a); });
      if (leg) hud(g, tl, tl.legs[p.i], p, u, d); else if (tl.stops[p.i].pics?.length) photos(g, c, tl.stops[p.i], t - p.a, p.b - p.a, tl.PH, tl.reveal); }
    if (p.type === 'intro' && G < .5) { const s = shown[0]; s.q = project(c, s.x, s.y); pin(g, s.q, tl.color, 15 * (1 - G * 2)); plate(g, s.q, s, s.k, tl.color); }
    if (p.type === 'outro') { names(g, c, shown, tl, 42, u > .3 ? [[0, yb(1150), FW, FH]] : [], t); const s = shown.at(-1); if (s.k > .01 && s.q) plate(g, s.q, s, s.k, tl.color); endCard(g, tl, u); }
    finish(g); if (used && G < 1) mapCredit(g);
    return miss;
  }
  function mapCredit(g) { // Apple Maps imagery is credited while it is on screen
    g.save(); g.font = `600 ${Math.round(22 * Z)}px Barlow, system-ui, sans-serif`; g.textAlign = 'right'; g.textBaseline = 'bottom'; g.fillStyle = 'rgba(255,255,255,.78)'; g.shadowColor = 'rgba(0,0,0,.6)'; g.shadowBlur = 6;
    g.fillText('Map: Apple Maps', FW - 40 * Z, FH - (ST.bars || 0) * Z - 34 * Z); g.restore(); }
  let grain = null;
  function finish(g) { // the look's finish over everything: vignette, paper grain, postcard border, cinema bars
    if (ST.vignette) { const v = g.createRadialGradient(FW / 2, FH / 2, FH * .3, FW / 2, FH / 2, FH * .72); v.addColorStop(0, 'rgba(0,0,0,0)'); v.addColorStop(1, `rgba(${ST.paper ? '60,34,10' : '0,0,0'},${ST.vignette})`); g.fillStyle = v; g.fillRect(0, 0, FW, FH); }
    if (ST.paper) { if (!grain) { grain = document.createElement('canvas'); grain.width = grain.height = 256; const x = grain.getContext('2d'), d = x.createImageData(256, 256); for (let i = 0; i < d.data.length; i += 4) { const n = Math.random() * 255 | 0; d.data[i] = d.data[i + 1] = d.data[i + 2] = n; d.data[i + 3] = 26; } x.putImageData(d, 0, 0); }
      g.save(); g.globalCompositeOperation = 'overlay'; g.fillStyle = g.createPattern(grain, 'repeat'); g.fillRect(0, 0, FW, FH); g.restore();
      g.save(); g.strokeStyle = ST.frame; g.lineWidth = 44 * Z; g.strokeRect(0, 0, FW, FH); g.strokeStyle = 'rgba(90,59,34,.35)'; g.lineWidth = 2; g.setLineDash([10, 8]); g.strokeRect(34, 34, FW - 68, FH - 68); g.restore(); }
    if (ST.bars) { const b = ST.bars * Z; g.fillStyle = '#000'; g.fillRect(0, 0, FW, b); g.fillRect(0, FH - b, FW, b); }
  }
  // What is under a point of the preview (frame pixels): a stop's pin, or a journey's line. For editing on the map.
  function pick(tl, t, px, py) {
    const { cam: c } = state(tl, t); if (globeA(c) > .3) return null; let best = null, bd = 64;
    tl.stops.forEach((s, i) => { const q = project(c, s.x, s.y); if (!q) return; const d = Math.hypot(q[0] - px, q[1] - py); if (d < bd) { bd = d; best = { type: 'stop', i, q }; } });
    if (best) return best; bd = 44;
    const seg = (a, b) => { const ux = b[0] - a[0], uy = b[1] - a[1], L = ux * ux + uy * uy, k = L ? cl(((px - a[0]) * ux + (py - a[1]) * uy) / L) : 0; return Math.hypot(a[0] + k * ux - px, a[1] + k * uy - py); };
    tl.legs.forEach((l, i) => { const n = Math.max(1, Math.floor(l.xs.length / 400)); let prev = null; for (let j = 0; j < l.xs.length; j += n) { const q = project(c, l.xs[j], l.ys[j]); if (q && prev) { const d = seg(prev, q); if (d < bd) { bd = d; best = { type: 'leg', i, q: [px, py] }; } } prev = q; } });
    return best;
  }
  // The place on the ground under a point of the preview.
  function unproject(tl, t, px, py) { const { cam: c } = state(tl, t), [x, y] = ground(c, px / FW - .5, (FH / 2 - py) / FW); return { lat: latOf(cl(y, .001, .999)) / R, lng: ((((x - .5) * 360) % 360) + 540) % 360 - 180 }; }
  async function settle(tl, t, w, stop) { // wait until everything this frame needs is in memory; false if it can't be had
    await ready; const end = performance.now() + 45000;
    for (let n = 0; ; n++) {
      if (stop?.() || lost) return false;
      const { cam: c, p } = state(tl, t), G = globeA(c), wait = [...(G < 1 ? needed(c, w).map(l => l.key) : []), ...(G ? GK : [])].map(tile).filter(t => !t.ok).map(t => t.wait).concat(soon(tl, p, t).filter(p => !p.get()).map(p => p.load()));
      if (!wait.length) return true; if (performance.now() > end) return false;
      await Promise.race([Promise.all(wait), new Promise(r => setTimeout(r, 1000))]); if (n) await new Promise(r => setTimeout(r, 120));
    }
  }
  // Every Apple Maps tile the whole video will need, in the order it needs them, so the app can fetch them ahead of
  // the drawing instead of the export stopping to wait for each one.
  function plan(tl, w) { const keys = new Set(); if (!detail() || !have) return []; for (let t = 0; t < tl.dur && keys.size < 900; t += .1) { const { cam: c } = state(tl, t); if (globeA(c) < 1) for (const l of needed(c, w)) if (fromApple(l.k)) keys.add(l.key); } return [...keys]; }
  async function warm(tl, t, w, span = 3) { await ready; for (let s = 0; s <= span; s += 1) if (t + s < tl.dur) { const { cam: c, p } = state(tl, t + s); soon(tl, p, t + s).forEach(p => p.get() || p.load()); if (c.globe && c.W > .04) GK.forEach(tile); if (globeA(c) < 1) needed(c, w).sort((a, b) => b.k - a.k).slice(0, 24).forEach(l => tile(l.key)); } }
  const api = { get kind() { return kind; }, get FW() { return FW; }, get FH() { return FH; }, SHAPES: Object.keys(SHAPES), shape, size, build, draw, avatar, settle, warm, plan, ready, dist, pick, unproject, STYLES: Object.keys(STYLES), REVEALS, onload: null, onlost: null, get lost() { return lost; } }; return api;
})();
