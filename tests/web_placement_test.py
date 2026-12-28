"""Checks where the renderer puts photos, and how it builds a trip from photos.

Runs the bundled page (TravelMapVideo/web) in headless WebKit, the engine Safari and the iPhone app use, and calls
its own functions: options() and placeShots() decide whether a photo shows at a place or along a journey, and plan()
turns photos with a place and a time into the stops of a trip. In a browser the page has no Apple Maps, so plan()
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
  const { options, placeShots, plan } = TVTest; window.plan = plan;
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
    "build from photos: a day in one city gives its sights":
        """(async () => { const t = await plan([P(48.8611, 2.3358, [9, 30]), P(48.8606, 2.3376, [10, 40]), P(48.8584, 2.2945, [13, 30]), P(48.858, 2.295, [14, 20]), P(48.853, 2.3499, [17])]);
            return same(t && t.stops.length, 3) || same(t.modes[0], 'walk'); })()""",
    "a chosen video length is kept":
        """(async () => { const S = (name, lat, lng) => ({ name, lat, lng, photos: [] }), doc = { title: 'x', modes: ['car', 'train'], stops: [S('Lisbon', 38.717, -9.133), S('Madrid', 40.417, -3.703), S('Barcelona', 41.389, 2.159)] };
            const out = []; for (const len of [20, 45]) out.push(Math.round((await TV.load({ ...doc, len }, 'test')).dur)); return same(out, [20, 45]); })()""",
    "build from photos: photos from one spot make no trip":
        "(async () => same(await plan([P(48.8606, 2.3376, [9]), P(48.8607, 2.3377, [11])]), null))()",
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
