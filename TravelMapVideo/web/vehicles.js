// Nine low-poly vehicles. Each faces +x, stands on z = 0 and is about 1 unit long.
const Vehicles = (() => {
  const T = THREE, mats = {};
  const M = (c, rough = .55, metal = 0) => mats[c + rough + metal] ||= new T.MeshStandardMaterial({ color: c, roughness: rough, metalness: metal });
  const glass = () => M('#16252e', .18, .3);
  const add = (g, geo, m, x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0) => { const o = new T.Mesh(geo, m); o.position.set(x, y, z); o.rotation.set(rx, ry, rz); o.castShadow = o.receiveShadow = true; g.add(o); return o; };
  // rounded block, centred on x/y, base at z
  const block = (g, l, w, h, m, x, y, z, r = .02) => {
    r = Math.min(r, l / 2.1, w / 2.1, h / 2.1); const a = l / 2 - r, b = w / 2 - r, s = new T.Shape();
    s.moveTo(-a, -b); s.lineTo(a, -b); s.lineTo(a, b); s.lineTo(-a, b); s.closePath();
    return add(g, new T.ExtrudeGeometry(s, { depth: h - 2 * r, bevelSize: r, bevelThickness: r, bevelSegments: 3 }), m, x, y, z + r);
  };
  // side profile (x,z points) given a width
  const slab = (g, pts, w, m, y = 0, r = .012) => {
    const s = new T.Shape(); pts.forEach(([x, z], i) => i ? s.lineTo(x, z) : s.moveTo(x, z)); s.closePath();
    return add(g, new T.ExtrudeGeometry(s, { depth: w - 2 * r, bevelSize: r, bevelThickness: r, bevelSegments: 2 }), m, 0, y + w / 2 - r, 0, Math.PI / 2);
  };
  const cyl = (g, r, h, m, x, y, z, axis = 'y', r2 = r) => add(g, new T.CylinderGeometry(r, r2, h, 24), m, x, y, z, axis === 'z' ? Math.PI / 2 : 0, 0, axis === 'x' ? -Math.PI / 2 : 0);
  const wheels = (g, xs, y, r, w = .05) => { for (const x of xs) for (const s of [-1, 1]) { cyl(g, r, w, M('#15181a', .9), x, s * y, r); cyl(g, r * .55, w + .008, M('#c9d0d4', .35, .5), x, s * y, r); } };
  // a rod or a limb between two points
  const tube = (g, m, r, a, b, round = false) => { const v = new T.Vector3(...b).sub(new T.Vector3(...a)), o = add(g, round ? new T.CapsuleGeometry(r, v.length(), 4, 10) : new T.CylinderGeometry(r, r, v.length(), 10), m, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2); o.quaternion.setFromUnitVectors(new T.Vector3(0, 1, 0), v.normalize()); return o; };
  // a rider seen from the side: hips, shoulders, hands and feet as [x, z]; arms and legs come in pairs
  const rider = (g, hip, sh, hand, knee, foot, top, bottom) => { const skin = M('#c98d66', .8);
    tube(g, top, .085, [hip[0], 0, hip[1]], [sh[0], 0, sh[1]], true); const hx = sh[0] + (sh[0] - hip[0]) * .35, hz = sh[1] + .11;
    add(g, new T.SphereGeometry(.075, 18, 14), skin, hx, 0, hz); add(g, new T.SphereGeometry(.085, 18, 12, 0, Math.PI * 2, 0, Math.PI / 2), M('#ffffff', .3), hx - .01, 0, hz + .015, Math.PI / 2);
    for (const s of [-1, 1]) { tube(g, top, .03, [sh[0], s * .1, sh[1] - .02], [hand[0], s * .15, hand[1]], true); tube(g, bottom, .04, [hip[0], s * .07, hip[1]], [knee[0], s * .1, knee[1]], true); tube(g, bottom, .034, [knee[0], s * .1, knee[1]], [foot[0], s * .1, foot[1]], true); add(g, new T.SphereGeometry(.03, 10, 8), skin, hand[0], s * .15, hand[1]); } };
  const wing = (g, pts, t, m, z) => { const s = new T.Shape(); pts.forEach(([x, y], i) => i ? s.lineTo(x, y) : s.moveTo(x, y)); s.closePath(); return add(g, new T.ExtrudeGeometry(s, { depth: t, bevelSize: .004, bevelThickness: .004, bevelSegments: 1 }), m, 0, 0, z); };

  const make = {
    plane() {
      const g = new T.Group(), white = M('#f7f9fa', .35), red = M('#ff4b2e', .45), grey = M('#aab6bd', .4, .3);
      const prof = [[0, -.5], [.018, -.49], [.036, -.42], [.052, -.3], [.056, -.15], [.056, .32], [.05, .4], [.034, .46], [.014, .495], [0, .5]].map(([r, x]) => new T.Vector2(r, x));
      add(g, new T.LatheGeometry(prof, 32), white, 0, 0, .1, 0, 0, -Math.PI / 2);
      for (const s of [-1, 1]) {
        wing(g, [[.14, s * .03], [-.1, s * .5], [-.17, s * .5], [-.07, s * .03]], .012, grey, .075);
        wing(g, [[-.1, s * .47], [-.13, s * .51], [-.18, s * .51], [-.17, s * .47]], .035, red, .08);
        wing(g, [[-.37, s * .01], [-.47, s * .18], [-.51, s * .18], [-.47, s * .01]], .009, grey, .11);
        cyl(g, .027, .12, white, .055, s * .175, .05, 'x', .021); cyl(g, .0275, .02, red, .108, s * .175, .05, 'x');
        for (let i = 0; i < 17; i++) add(g, new T.BoxGeometry(.012, .004, .014), glass(), .3 - i * .036, s * .0535, .118);
      }
      slab(g, [[-.34, .14], [-.46, .3], [-.51, .3], [-.485, .13]], .016, red, 0, .004);
      add(g, new T.BoxGeometry(.03, .05, .018), glass(), .43, 0, .13, 0, .5);
      return g;
    },
    car() {
      const g = new T.Group(), red = M('#e3231b', .25, .25);
      slab(g, [[-.48, .09], [-.5, .19], [-.46, .245], [-.3, .255], [.1, .235], [.42, .18], [.5, .13], [.49, .07], [.3, .055], [-.4, .055]], .42, red, 0, .03);
      slab(g, [[-.36, .235], [-.2, .345], [.0, .35], [.17, .23]], .33, glass(), 0, .02);
      block(g, .2, .28, .02, red, -.1, 0, .352, .009);
      block(g, .06, .4, .018, M('#15181a'), -.46, 0, .29, .008); for (const s of [-1, 1]) { block(g, .03, .03, .05, M('#15181a'), -.45, s * .13, .24, .005);
        block(g, .05, .09, .02, M('#fff6d8', .2), .43, s * .15, .165, .008); block(g, .02, .1, .03, M('#7a0d08', .3), -.515, s * .14, .17, .006); block(g, .05, .035, .03, red, .1, s * .215, .25, .01); }
      wheels(g, [.29, -.29], .2, .085, .06); return g;
    },
    bus() {
      const g = new T.Group(), body = M('#ffffff', .4), stripe = M('#ff4b2e', .5);
      block(g, 1, .3, .33, body, 0, 0, .05, .035); block(g, 1.004, .304, .05, stripe, 0, 0, .1, .02);
      block(g, .94, .308, .115, glass(), 0, 0, .2, .015); block(g, .03, .27, .19, glass(), .493, 0, .16, .012);
      for (let i = -2; i <= 2; i++) add(g, new T.BoxGeometry(.018, .312, .115), body, i * .17, 0, .257);
      block(g, .22, .2, .035, M('#c9d0d4'), -.2, 0, .375, .012); block(g, .1, .14, .02, M('#c9d0d4'), .2, 0, .378, .008);
      for (const s of [-1, 1]) block(g, .02, .06, .035, M('#fff6d8', .2), .497, s * .1, .085, .008);
      wheels(g, [.31, -.29], .13, .07, .05); return g;
    },
    coach() {
      const g = new T.Group(); block(g, .56, .2, .22, M('#f4f6f7', .4), 0, 0, .045, .03); block(g, .564, .204, .035, M('#ff4b2e'), 0, 0, .09, .012);
      block(g, .5, .208, .07, glass(), 0, 0, .15, .01); for (let i = -2; i <= 2; i++) add(g, new T.BoxGeometry(.016, .211, .07), M('#f4f6f7', .4), i * .09, 0, .185);
      block(g, .52, .12, .016, M('#9aa7ae'), 0, 0, .262, .006); block(g, .5, .14, .05, M('#20282c', .8), 0, 0, 0, .01); return g;
    },
    engine() {
      const g = new T.Group(), red = M('#ff4b2e', .35);
      slab(g, [[-.28, .045], [-.28, .255], [-.24, .27], [.06, .27], [.17, .235], [.27, .13], [.29, .075], [.27, .045]], .2, red, 0, .025);
      slab(g, [[.075, .262], [.165, .228], [.222, .172], [.13, .172]], .206, glass(), 0, .006); block(g, .24, .208, .06, glass(), -.13, 0, .16, .01);
      block(g, .3, .1, .018, M('#9aa7ae'), -.1, 0, .27, .007); block(g, .5, .14, .05, M('#20282c', .8), 0, 0, 0, .01);
      for (const s of [-1, 1]) block(g, .02, .04, .025, M('#fff6d8', .2), .277, s * .06, .085, .006); return g;
    },
    bike() {
      const g = new T.Group(), blk = M('#15181a', .8), red = M('#ff4b2e', .35, .1), jacket = M('#1f5f8b', .7), skin = M('#c98d66', .8), chrome = M('#c9d0d4', .3, .6);
      for (const x of [.3, -.29]) { add(g, new T.TorusGeometry(.125, .036, 12, 28), blk, x, 0, .16, Math.PI / 2); cyl(g, .05, .04, chrome, x, 0, .16); }
      slab(g, [[.2, .3], [.14, .4], [-.02, .4], [-.06, .33], [-.02, .18], [.12, .18]], .12, red); block(g, .28, .12, .05, blk, -.17, 0, .33, .02); block(g, .2, .13, .13, chrome, .02, 0, .13, .03);
      slab(g, [[-.24, .36], [-.42, .43], [-.42, .39], [-.26, .3]], .08, red); add(g, new T.CylinderGeometry(.014, .014, .36), chrome, .24, 0, .31, Math.PI / 2, 0, 0).rotation.set(Math.PI / 2, 0, .36);
      add(g, new T.CylinderGeometry(.012, .012, .32), blk, .16, 0, .47); add(g, new T.SphereGeometry(.035, 14, 10), M('#fff6d8', .2), .24, 0, .4);
      const torso = add(g, new T.CapsuleGeometry(.085, .16, 6, 16), jacket, -.06, 0, .53, Math.PI / 2); torso.rotation.set(Math.PI / 2, 0, -.35);
      add(g, new T.SphereGeometry(.088, 20, 16), M('#ffffff', .25), .02, 0, .73); add(g, new T.SphereGeometry(.07, 18, 12), glass(), .05, 0, .73); block(g, .1, .16, .15, M('#3b4a2f', .9), -.17, 0, .46, .03);
      const limb = (m, r, a, b) => { const v = new T.Vector3(...b).sub(new T.Vector3(...a)), o = add(g, new T.CapsuleGeometry(r, v.length(), 4, 10), m, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2); o.quaternion.setFromUnitVectors(new T.Vector3(0, 1, 0), v.normalize()); };
      for (const s of [-1, 1]) { limb(jacket, .03, [0, s * .1, .6], [.15, s * .14, .48]); limb(M('#26343c', .9), .04, [-.1, s * .07, .4], [.08, s * .1, .33]); limb(M('#26343c', .9), .034, [.08, s * .1, .33], [-.01, s * .1, .15]); }
      return g;
    },
    cycle() {
      const g = new T.Group(), blk = M('#15181a', .8), frame = M('#19b8e6', .35, .2), chrome = M('#c9d0d4', .3, .6);
      for (const x of [.3, -.3]) { add(g, new T.TorusGeometry(.17, .02, 10, 32), blk, x, 0, .19, Math.PI / 2); cyl(g, .025, .05, chrome, x, 0, .19);
        for (let i = 0; i < 8; i++) { const a = i * Math.PI / 8; tube(g, chrome, .003, [x - Math.cos(a) * .155, 0, .19 - Math.sin(a) * .155], [x + Math.cos(a) * .155, 0, .19 + Math.sin(a) * .155]); } }
      const R = [-.3, 0, .19], F = [.3, 0, .19], B = [-.03, 0, .17], S = [-.1, 0, .46], H = [.2, 0, .47], Hb = [.23, 0, .38];
      for (const [a, b] of [[S, B], [B, Hb], [[-.09, 0, .43], H], [H, Hb], [Hb, F]]) tube(g, frame, .017, a, b);
      for (const s of [-1, 1]) { tube(g, frame, .011, [R[0], s * .03, R[2]], [B[0], s * .02, B[2]]); tube(g, frame, .011, [R[0], s * .03, R[2]], [S[0], s * .015, S[2] - .02]); }
      tube(g, chrome, .012, H, [.17, 0, .55]); tube(g, blk, .013, [.17, -.15, .55], [.17, .15, .55]); block(g, .13, .07, .03, blk, -.12, 0, .47, .012); cyl(g, .045, .03, chrome, B[0], 0, B[2]);
      rider(g, [-.11, .55], [.06, .8], [.17, .56], [.05, .43], [-.02, .17], M('#ff4b2e', .75), M('#26343c', .9));
      return g;
    },
    scooter() {
      const g = new T.Group(), body = M('#7fd1c3', .3, .15), blk = M('#15181a', .8), chrome = M('#c9d0d4', .3, .6);
      for (const x of [.3, -.27]) { add(g, new T.TorusGeometry(.085, .035, 12, 28), blk, x, 0, .12, Math.PI / 2); cyl(g, .045, .05, chrome, x, 0, .12); }
      slab(g, [[-.44, .2], [-.42, .33], [-.33, .41], [-.06, .41], [-.01, .3], [-.01, .16], [-.36, .13]], .26, body, 0, .03);
      block(g, .22, .18, .035, body, .1, 0, .13, .012); slab(g, [[.19, .14], [.27, .14], [.31, .5], [.27, .58], [.22, .55]], .22, body, 0, .02);
      slab(g, [[.2, .2], [.25, .27], [.39, .25], [.4, .19]], .1, body, 0, .015); tube(g, chrome, .016, [.29, 0, .55], [.3, 0, .2]);
      block(g, .08, .12, .06, body, .26, 0, .6, .02); tube(g, blk, .013, [.25, -.18, .64], [.25, .18, .64]); add(g, new T.SphereGeometry(.035, 14, 10), M('#fff6d8', .2), .31, 0, .63);
      block(g, .3, .16, .05, M('#5a3b2a', .8), -.2, 0, .41, .02); block(g, .03, .1, .03, M('#7a0d08', .3), -.44, 0, .26, .008);
      rider(g, [-.16, .52], [-.09, .8], [.23, .64], [.06, .5], [.1, .18], M('#f2c14e', .75), M('#1f5f8b', .85));
      return g;
    },
    ship() {
      const g = new T.Group(), white = M('#fbfcfc', .4), navy = M('#143a5a', .45);
      const hull = (k, h, m, z) => { const s = new T.Shape(); s.moveTo(-.5 * k, -.11 * k); s.lineTo(.22 * k, -.11 * k); s.quadraticCurveTo(.42 * k, -.09 * k, .52 * k, 0); s.quadraticCurveTo(.42 * k, .09 * k, .22 * k, .11 * k); s.lineTo(-.5 * k, .11 * k); s.closePath(); return add(g, new T.ExtrudeGeometry(s, { depth: h, bevelSize: .006, bevelThickness: .006, bevelSegments: 2 }), m, 0, 0, z); };
      hull(1, .075, navy, 0); hull(1.01, .02, white, .08);
      const deck = [[.76, .2, -.07], [.7, .19, -.08], [.6, .17, -.09], [.44, .15, -.12]]; deck.forEach(([l, w, x], i) => { block(g, l, w, .036, white, x, 0, .105 + i * .045, .01); block(g, l * .97, w + .004, .015, glass(), x, 0, .117 + i * .045, .003); });
      block(g, .08, .2, .035, glass(), .24, 0, .2, .008); block(g, .1, .08, .1, M('#ff4b2e', .4), -.2, 0, .28, .02); block(g, .103, .083, .02, white, -.2, 0, .33, .006); block(g, .12, .08, .008, M('#38b6d8', .15), .0, 0, .285, .003);
      for (const s of [-1, 1]) for (let i = 0; i < 6; i++) block(g, .05, .018, .018, M('#ff9a3d'), .15 - i * .09, s * .108, .115, .006);
      return g;
    },
    walk() {
      const g = new T.Group(), skin = M('#c98d66', .8), top = M('#ff4b2e', .8), trouser = M('#26424f', .9), boot = M('#4a3222', .9);
      const leg = s => { const p = new T.Group(); p.position.set(0, s * .065, .4); add(p, new T.CapsuleGeometry(.048, .24, 6, 12), trouser, 0, 0, -.17, Math.PI / 2); const b = block(p, .15, .085, .07, boot, .025, 0, -.4, .02); g.add(p); return p; };
      const arm = s => { const p = new T.Group(); p.position.set(0, s * .15, .72); add(p, new T.CapsuleGeometry(.036, .2, 6, 12), top, 0, 0, -.12, Math.PI / 2); add(p, new T.SphereGeometry(.038, 12, 10), skin, 0, 0, -.27); if (s > 0) add(p, new T.CylinderGeometry(.011, .011, .62), boot, .04, 0, -.4, Math.PI / 2); g.add(p); return p; };
      const L = leg(-1), R = leg(1), A = arm(-1), B = arm(1);
      const t = add(g, new T.CapsuleGeometry(.115, .2, 8, 18), top, 0, 0, .58, Math.PI / 2); t.scale.set(.85, 1, 1.1);
      block(g, .17, .25, .34, M('#1f7a6d', .85), -.17, 0, .47, .05); block(g, .1, .2, .12, M('#17594f', .85), -.27, 0, .5, .03); cyl(g, .05, .3, M('#f2c14e', .9), -.17, 0, .86);
      add(g, new T.SphereGeometry(.095, 20, 16), skin, .02, 0, .91); cyl(g, .17, .018, M('#e7d3a1', .9), .02, 0, .96, 'z'); cyl(g, .085, .08, M('#e7d3a1', .9), .02, 0, 1.0, 'z', .1);
      g.step = a => { L.rotation.y = Math.sin(a) * .55; R.rotation.y = -Math.sin(a) * .55; A.rotation.y = -Math.sin(a) * .5; B.rotation.y = Math.sin(a) * .35; };
      return g;
    }
  };
  const size = { plane: 300, car: 205, bus: 250, train: 250, bike: 205, cycle: 200, scooter: 200, ship: 290, walk: 185 }; // px on the 1080 frame
  const cache = {}, get = (k, i = 0) => cache[k + i] ||= make[k]();
  return { size, get };
})();
