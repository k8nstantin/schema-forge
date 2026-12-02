#!/usr/bin/env python3
"""What schema-forge serve worked out of each design's relations (task SF-158, step 10), as counts, never a name, so it
can be run on the owner's private schema: per design, its objects; its links by verb and by source; how many name an
object of the design, how many name nothing in it, and how many are patterns of names built while they run; the
objects with a body that states nothing; how long the links took to answer the first time (worked out and written)
and the second (from memory); and how long the impact walk takes from the object with the most links, both ways, two
steps, with how many objects and links it reaches.

  python3 tools/ui/relations_report.py --base http://127.0.0.1:PORT

The server is the one tools/ui/canvas_proofs.py --keep leaves running, or schema-forge serve: its address is what it
printed. No token: a request outside a browser sends no Origin, which a GET needs none for (task SF-88, step 5).
"""
import collections
import json
import sys
import time
import urllib.request

ARGS = sys.argv[1:]


def arg(name):
    if name not in ARGS:
        print(__doc__)
        raise SystemExit(2)
    return ARGS[ARGS.index(name) + 1]


BASE = arg("--base").rstrip("/")
BODIES = ("procedure", "function", "trigger", "event", "view")


def get(path):
    started = time.monotonic()
    request = urllib.request.Request(BASE + path)
    with urllib.request.urlopen(request, timeout=300) as r:
        body = json.load(r)
    return body, time.monotonic() - started


def main():
    designs, _ = get("/api/designs")
    for n, d in enumerate(designs, 1):
        view, _ = get(f"/api/designs/{d['id']}")
        links, first = get(f"/api/designs/{d['id']}/links")
        _, second = get(f"/api/designs/{d['id']}/links")
        rows = links["links"]
        kinds = collections.Counter(o["kind"] for o in view["objects"])
        verbs = collections.Counter(l["verb"] for l in rows)
        sources = collections.Counter(l["source"] for l in rows)
        resolved = sum(1 for l in rows if l["target"])
        patterns = sum(1 for l in rows if not l["target"] and l["pattern"])
        unresolved = len(rows) - resolved - patterns
        stating = {l["object"] for l in rows if l["source"] == "body"}
        silent = sum(1 for o in view["objects"] if o["kind"] in BODIES and o["id"] not in stating)
        with_body = sum(kinds[k] for k in BODIES)
        print(f"design {n} (counts only): {len(view['objects'])} objects, {with_body} with a body")
        print(f"  links: {len(rows)}; by verb {dict(sorted(verbs.items()))}; by source {dict(sorted(sources.items()))}")
        print(f"  {resolved} name an object of the design, {unresolved} name nothing in it, {patterns} are patterns")
        print(f"  {silent} of the {with_body} objects with a body state nothing about another object (a trigger's table aside)")
        print(f"  the links answered in {first * 1000:.0f} ms the first time, {second * 1000:.0f} ms from memory")
        if rows:
            busiest = collections.Counter(l["object"] for l in rows).most_common(1)[0][0]
            impact, took = get(f"/api/designs/{d['id']}/impact/{busiest}?direction=both&depth=2")
            print(f"  the walk from the object with the most links, both ways, two steps: {len(impact['nodes']) - 1} objects, "
                  f"{len(impact['edges'])} links, in {took * 1000:.0f} ms{' (stopped at the most a chart draws)' if impact['truncated'] else ''}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
