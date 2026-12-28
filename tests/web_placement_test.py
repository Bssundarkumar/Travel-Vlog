"""Checks where the renderer puts photos, and how it builds a trip from photos.

Runs the bundled page (TravelMapVideo/web) in headless WebKit, the engine Safari and the iPhone app use, and calls
its own functions: options() and placeShots() decide whether a photo shows at a place or along a journey, and plan()
turns photos with a place and a time into the stops of a trip; fromTrack() turns a GPS recording (a road trip, a hike,
a bike loop, a day in town) into one. In a browser the page has no Apple Maps, so plan()
names places from the bundled town list.

Needs Python 3 and Playwright with WebKit (pip install playwright, then playwright install webkit).
Run from the repository's top folder:  python3 tests/web_placement_test.py
"""
import functools
import http.server
import pathlib
import sys
import threading

from playwright.sync_api import sync_playwright

WEB = pathlib.Path(__file__).resolve().parent.parent / "TravelMapVideo" / "web"

# Hours past 24 are the next days. Each check is a JavaScript expression run in the page; it returns null when right, or what went wrong.
SETUP = """
  window.line = (a, b, n = 40) => { const p = []; for (let i = 0; i <= n; i++) p.push(a[1] + (b[1] - a[1]) * i / n, a[0] + (b[0] - a[0]) * i / n); return p; };
  window.where = o => o.why ? 'nowhere' : o.leg !== undefined ? 'leg ' + o.leg : 'stop ' + o.stop;
  window.P = (lat, lng, at) => ({ lat, lng, ...(at ? { at: Date.UTC(2025, 6, 10, ...at) } : {}) });
  // Lisbon to Madrid to Barcelona, and Louvre to Eiffel Tower to Notre-Dame, as straight journeys
  window.road = { stops: [P(38.717, -9.133), P(40.417, -3.703), P(41.389, 2.159)] };
  road.legs = [{ path: line([38.717, -9.133], [40.417, -3.703]) }, { path: line([40.417, -3.703], [41.389, 2.159]) }];
  window.town = { stops: [P(48.8606, 2.3376), P(48.8584, 2.2945), P(48.853, 2.3499)] };
  town.legs = [{ path: line([48.8606, 2.3376], [48.8584, 2.2945]) }, { path: line([48.8584, 2.2945], [48.853, 2.3499]) }];
  const { options, placeShots, plan, fromTrack } = TVTest; window.plan = plan; window.fromTrack = fromTrack;
  // a recording as the app keeps it, [seconds, lat, lng, ...]: from the start, each step goes to a point at a speed in km/h,
  // with a point every 10 seconds, then waits there a number of minutes (one point a minute, as a phone standing still)
  window.rec = (start, steps) => { const out = []; let t = Date.UTC(2025, 6, 10, 9) / 1000, [la, ln] = start; out.push(t, la, ln);
    for (const [to, kmh, wait = 0] of steps) { const km = Math.hypot((to[0] - la) * 111.2, (to[1] - ln) * 111.2 * Math.cos(la * Math.PI / 180)), n = Math.max(1, Math.ceil(km / (kmh / 360)));
      for (let i = 1; i <= n; i++) { t += km / kmh * 3600 / n; out.push(t, la + (to[0] - la) * i / n, ln + (to[1] - ln) * i / n); } [la, ln] = to;
      for (let m = 0; m < wait; m++) { t += 60; out.push(t, la, ln); } }
    return out; };
  window.ring = (c, km, k = 24) => Array.from({ length: k }, (_, i) => [c[0] + km / 111.2 * Math.sin(2 * Math.PI * (i + 1) / k), c[1] + km / 111.2 / Math.cos(c[0] * Math.PI / 180) * (1 - Math.cos(2 * Math.PI * (i + 1) / k))]);
  window.shape = t => t && { n: t.stops.length, modes: t.modes };
  // the same with heights, as the app records them: f(km from the start) in metres plus a GPS wobble of up to 6 m
  window.withAlt = (flat, f) => { const out = []; for (let i = 0; i < flat.length; i += 3) { const k = Math.hypot((flat[i + 1] - flat[1]) * 111.2, (flat[i + 2] - flat[2]) * 111.2 * Math.cos(flat[1] * Math.PI / 180)); out.push(flat[i], flat[i + 1], flat[i + 2], f(k) + 6 * Math.sin(i * 7.3)); } return out; };
  window.put = (trip, shots) => placeShots(shots, trip.stops, trip.legs).map(where);
  window.same = (got, want) => JSON.stringify(got) === JSON.stringify(want) ? null : `got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`;
"""

CHECKS = {
    "road trip: a photo in town shows at the place":
        "same(put(road, [P(40.42, -3.71)]), ['stop 1'])",
    "road trip: a photo halfway shows on the journey":
        "same(put(road, [P(39.5, -6.5)]), ['leg 0'])",
    "road trip: a photo far from the route asks for a place":
        "same(put(road, [P(45, 10)]), ['nowhere'])",
    "town trip: a photo at the Louvre shows at the Louvre":
        "same(put(town, [P(48.8606, 2.3376)]), ['stop 0'])",
    "town trip: a photo between the Louvre and the Eiffel Tower shows on that walk":
        "same(put(town, [P(48.8595, 2.316)]), ['leg 0'])",
    "town trip: a photo between the Eiffel Tower and Notre-Dame shows on that walk":
        "same(put(town, [P(48.8557, 2.322)]), ['leg 1'])",
    "photos with times follow the trip's order":
        "same(put(road, [P(39.5, -6.5, [9]), P(40.417, -3.703, [14]), P(41, -1, [20])]), ['leg 0', 'stop 1', 'leg 1'])",
    "build from photos: a road trip gives its towns":
        """(async () => { const t = await plan([P(38.717, -9.133, [8]), P(38.71, -9.14, [12]), P(40.417, -3.703, [18]), P(40.42, -3.69, [33]), P(41.389, 2.159, [44])]);
            return same(t && t.stops.map(s => s.name), ['Lisbon', 'Madrid', 'Barcelona']); })()""",
    "build from photos: a short stop on the way (2 photos in an hour) is passed through":
        """(async () => { const t = await plan([P(38.717, -9.133, [8]), P(38.71, -9.14, [12]), P(40.417, -3.703, [18]), P(40.42, -3.69, [19]), P(41.389, 2.159, [26])]);
            return same(t && t.stops.map(s => s.name), ['Lisbon', 'Barcelona']); })()""",
    "build from photos: one photo in each town, days apart, keeps every town":
        """(async () => { const t = await plan([P(38.717, -9.133, [8]), P(40.417, -3.703, [56]), P(41.389, 2.159, [104])]);
            return same(t && t.stops.map(s => s.name), ['Lisbon', 'Madrid', 'Barcelona']); })()""",
    "build from photos: a day in one city gives its sights":
        """(async () => { const t = await plan([P(48.8611, 2.3358, [9, 30]), P(48.8606, 2.3376, [10, 40]), P(48.8584, 2.2945, [13, 30]), P(48.858, 2.295, [14, 20]), P(48.853, 2.3499, [17])]);
            return same(t && t.stops.length, 3) || same(t.modes[0], 'walk'); })()""",
    "a chosen video length is kept":
        """(async () => { const S = (name, lat, lng) => ({ name, lat, lng, photos: [] }), doc = { title: 'x', modes: ['car', 'train'], stops: [S('Lisbon', 38.717, -9.133), S('Madrid', 40.417, -3.703), S('Barcelona', 41.389, 2.159)] };
            const out = []; for (const len of [20, 45]) out.push(Math.round((await TV.load({ ...doc, len }, 'test')).dur)); return same(out, [20, 45]); })()""",
    "build from photos: photos from one spot make no trip":
        "(async () => same(await plan([P(48.8606, 2.3376, [9]), P(48.8607, 2.3377, [11])]), null))()",
    "recording: a road trip with a coffee stop gives its two towns, by car":
        "(async () => same(shape(await fromTrack(rec([38.717, -9.133], [[[39.5, -6.5], 95, 20], [[40.417, -3.703], 95]]))), { n: 2, modes: ['car'] }))()",
    "recording: a road trip with a night in Madrid keeps Madrid":
        "(async () => same(shape(await fromTrack(rec([38.717, -9.133], [[[40.417, -3.703], 95, 600], [[41.389, 2.159], 95]]))), { n: 3, modes: ['car', 'car'] }))()",
    "recording: a loop hike gives the start, its farthest point and the finish, on foot":
        """(async () => { const t = await fromTrack(rec([46.62, 7.9], ring([46.62, 7.9], 1.5).map(p => [p, 4])));
            return same(shape(t), { n: 3, modes: ['walk', 'walk'] }) || (Math.abs(t.stops[1].lng - 7.9) > .03 ? null : 'the middle place is not the far side of the loop'); })()""",
    "recording: an out-and-back hike with lunch at the top gives the top as a place":
        "(async () => same(shape(await fromTrack(rec([46.62, 7.9], [[[46.65, 7.93], 3.5, 40], [[46.62, 7.9], 4]]))), { n: 3, modes: ['walk', 'walk'] }))()",
    "recording: a bike loop is a bicycle ride":
        "(async () => same(shape(await fromTrack(rec([52.37, 4.9], ring([52.37, 4.9], 5).map(p => [p, 19])))), { n: 3, modes: ['cycle', 'cycle'] }))()",
    "recording: a day in Paris gives the sights where you stayed":
        """(async () => same(shape(await fromTrack(rec([48.8606, 2.3376], [[[48.8584, 2.2945], 4.5, 60], [[48.853, 2.3499], 4.5, 45]]))), { n: 3, modes: ['walk', 'walk'] }))()""",
    "recording: a drive across town is by car":
        "(async () => same(shape(await fromTrack(rec([48.8606, 2.3376], [[[48.8584, 2.2945], 45, 30], [[48.80, 2.13], 70]])))?.modes, ['car', 'car']))()",
    "recording: a loop that ends where it began opens as a trip that follows the trail":
        """(async () => { const t = await fromTrack(rec([46.62, 7.9], ring([46.62, 7.9], 1.5).map(p => [p, 4]))), tl = await TV.load({ title: t.title, stops: t.stops, modes: t.modes, tracks: t.tracks }, 'test');
            return tl.ready && tl.legs.length === 2 && tl.legs.every(l => /^4\\.\\d km$/.test(l.km)) ? null : `got ${JSON.stringify(tl.legs)}`; })()""",
    "recording: a hike to a summit 400 m up counts the climb and the highest point":
        """(async () => { const t = await fromTrack(withAlt(rec([46.62, 7.9], [[[46.65, 7.93], 3.5, 40], [[46.62, 7.9], 4]]), k => 1000 + 400 * Math.min(1, k / 4.08)), 4), v = Object.values(t.tracks);
            const up = v.map(x => x.up), top = Math.max(...v.map(x => x.top)); return Math.abs(up[0] - 400) < 25 && up[1] < 25 && Math.abs(top - 1400) < 15 && v.every(x => x.alt.length === x.path.length / 2) ? null : `climbs ${up}, top ${top}`; })()""",
    "recording: heights show on the end card, and old recordings without them still work":
        """(async () => { const t = await fromTrack(withAlt(rec([46.62, 7.9], [[[46.65, 7.93], 3.5, 40], [[46.62, 7.9], 4]]), k => 1000 + 400 * Math.min(1, k / 4.08)), 4);
            await TV.load({ title: t.title, stops: t.stops, modes: t.modes, tracks: t.tracks }, 'test'); const flat = rec([46.62, 7.9], [[[46.65, 7.93], 3.5, 40]]), old = [];
            for (let i = 0; i < flat.length; i += 3) old.push(flat[i], flat[i + 1], flat[i + 2], -100000); const o = await fromTrack(old, 4);
            return o && !Object.values(o.tracks)[0].alt ? null : 'a recording without heights got some'; })()""",
    "recording: a bad first fix and a GPS spike don't turn a bike loop into a car journey":
        """(async () => { const f = rec([52.37, 4.9], ring([52.37, 4.9], 5).map(p => [p, 19])); f.splice(30, 0, f[30] - 5, 52.4, 4.95); f.unshift(f[0] - 9, 52.366, 4.9);
            return same(shape(await fromTrack(f)), { n: 3, modes: ['cycle', 'cycle'] }); })()""",
    "recording: a chosen hike is on foot all the way, even where it was fast":
        """(async () => { const t = await fromTrack(rec([46.62, 7.9], [[[46.65, 7.93], 12, 30], [[46.62, 7.9], 4]]), 3, 'hike');
            return same([shape(t), t.kind, t.title.split(' ')[0]], [{ n: 3, modes: ['walk', 'walk'] }, 'hike', 'Hike']); })()""",
    "recording: a chosen long bike ride keeps a ride's stops, by bicycle":
        """(async () => { const t = await fromTrack(rec([52.37, 4.9], [[[52.6, 5.3], 24, 25], [[52.37, 4.9], 24]]), 3, 'bike');
            return same([shape(t), t.kind], [{ n: 3, modes: ['cycle', 'cycle'] }, 'bike']); })()""",
    "recording: a road trip chosen as one still guesses the vehicle":
        "(async () => same(shape(await fromTrack(rec([38.717, -9.133], [[[40.417, -3.703], 95]]), 3, 'road')), { n: 2, modes: ['car'] }))()",
    "recording: a hike opens and keeps its kind":
        """(async () => { const t = await fromTrack(withAlt(rec([46.62, 7.9], [[[46.65, 7.93], 3.5, 40], [[46.62, 7.9], 4]]), k => 1000 + 400 * Math.min(1, k / 4.08)), 4, 'hike');
            await TV.load({ title: t.title, stops: t.stops, modes: t.modes, tracks: t.tracks, kind: t.kind }, 'test'); return same(JSON.parse(localStorage.getItem('travel-map-video:trip') || '{}').kind, 'hike'); })()""",
    "recording: a short out-and-back walk of 500 m makes a trip with its turnaround":
        "(async () => same(shape(await fromTrack(rec([46.62, 7.9], [[[46.622, 7.9015], 2.5], [[46.62, 7.9], 2.5]]), 3, 'hike')), { n: 3, modes: ['walk', 'walk'] }))()",
    "recording: standing in one spot makes no trip":
        "(async () => same(await fromTrack(rec([48.8606, 2.3376], [[[48.8607, 2.3377], 3, 90]])), null))()",
}


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def main():
    handler = functools.partial(Quiet, directory=str(WEB))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    failed = 0
    with sync_playwright() as p:
        browser = p.webkit.launch()
        page = browser.new_page()
        page.goto(f"http://127.0.0.1:{server.server_port}/index.html")
        page.wait_for_function("!document.getElementById('export').disabled", timeout=60000)
        page.evaluate(f"() => {{ {SETUP} }}")
        for name, expr in CHECKS.items():
            try:
                problem = page.evaluate(f"async () => await ({expr})")
            except Exception as e:  # a script error is a failure too
                problem = str(e).splitlines()[0]
            print(("ok    " if problem is None else "FAIL  ") + name + ("" if problem is None else f": {problem}"))
            failed += problem is not None
        browser.close()
    server.shutdown()
    print(f"{len(CHECKS) - failed} of {len(CHECKS)} passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
