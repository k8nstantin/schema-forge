#!/usr/bin/env python3
"""Reports on a tools/mysql/variables_harvest.py file: for each server, how the runtime probe ended (settable, read
only, or refused for another reason, with the server's own messages grouped by their shape and counted), and the
variables per category; --show NAME prints one variable's whole record on every server.

  python3 tools/mysql/variables_report.py FILE [--show NAME ...] [--members] [--same-as FILE2] [--compact OUT [--varies FILE2]]

--members lists each category's variables; --compact writes the catalog a page reads (no SQLSTATEs, no indentation),
with --varies FILE2 marking each variable whose value differs between the two harvests' fresh servers.

--same-as compares two harvests field by field and lists every variable whose record differs (a fresh server's own
identity, such as server_uuid or hostname, is expected to); exit 1 if the variable sets or any probe result differ.
"""
import json
import re
import sys
from collections import Counter


def shape(message):
    return re.sub(r"'[^']*'", "'…'", message)


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    data = json.load(open(argv[0]))
    shows = [argv[i + 1] for i, a in enumerate(argv) if a == "--show" and i + 1 < len(argv)]
    if "--compact" in argv:  # the catalog a page reads: every field but the SQLSTATEs, without indentation
        # --varies FILE2: a second harvest; a variable whose value differs between the two fresh servers is the
        # server's own (its hostname, uuid, a file named after it), marked so a page does not show it as a default
        second = json.load(open(argv[argv.index("--varies") + 1])) if "--varies" in argv else {}
        out = {}
        for image, h in data.items():
            vs = {}
            other = second.get(image, {}).get("variables", {})
            for n, v in h["variables"].items():
                vs[n] = {k: ({"errno": x["errno"], "message": x["message"]} if isinstance(x, dict) else x) for k, x in v.items()}
                if n in other and (other[n].get("global") != v.get("global") or other[n].get("session") != v.get("session")):
                    vs[n]["varies"] = True
            out[image] = {"version": h["version"], "options": h["options"], "probe": h["probe"],
                          "category_source": h["category_source"], "variables": vs}
        with open(argv[argv.index("--compact") + 1], "w") as f:
            json.dump(out, f, separators=(",", ":"), sort_keys=True)
        print(f"wrote {argv[argv.index('--compact') + 1]}")
        return 0
    if "--same-as" in argv:
        other = json.load(open(argv[argv.index("--same-as") + 1]))
        bad = 0
        for image in sorted(set(data) | set(other)):
            a, b = data.get(image, {}).get("variables"), other.get(image, {}).get("variables")
            if a is None or b is None:
                print(f"DIFF  {image}: in one harvest only")
                bad += 1
                continue
            if set(a) != set(b):
                print(f"DIFF  {image}: variables only in the first {sorted(set(a) - set(b))}, only in the second {sorted(set(b) - set(a))}")
                bad += 1
            vals, probes = [], []
            for n in sorted(set(a) & set(b)):
                for k in sorted(set(a[n]) | set(b[n])):
                    if a[n].get(k) != b[n].get(k):
                        (probes if k.startswith(("set_", "persist_only", "scope")) else vals).append(f"{n}.{k}")
            print(f"{'DIFF' if probes else 'same'}  {image}: probe results differ {len(probes)} {probes[:10]}; "
                  f"values differ {len(vals)}: {', '.join(vals)}")
            bad += bool(probes)
        return 1 if bad else 0
    for image, h in sorted(data.items()):
        vs = h["variables"]
        print(f"== {image} {h['version'][0]}: {len(vs)} variables")
        for kind in ("set_global", "set_session"):
            ok = sum(1 for v in vs.values() if v.get(kind) is True)
            msgs = Counter(f"{v[kind]['errno']} {shape(v[kind]['message'])}" for v in vs.values() if isinstance(v.get(kind), dict))
            print(f"  {kind}: settable {ok}; refused {sum(msgs.values())}")
            for m, n in msgs.most_common():
                print(f"    {n:4}  {m}")
        po = Counter("accepted" if v["persist_only"] is True else shape(v["persist_only"]["message"])
                     for v in vs.values() if "persist_only" in v)
        if po:
            print("  persist_only on the read-only ones: " + "; ".join(f"{m} {n}" for m, n in po.most_common()))
        print("  scope: " + ", ".join(f"{k} {n}" for k, n in Counter(v["scope"] for v in vs.values()).most_common()))
        print("  in Other: " + ", ".join(sorted(n for n, v in vs.items() if v["category"] == "Other")))
        cats = Counter(v["category"] for v in vs.values())
        print("  categories: " + ", ".join(f"{c} {n}" for c, n in cats.most_common()))
        if "--members" in argv:
            for c in sorted(cats):
                print(f"  [{c}] " + ", ".join(sorted(n for n, v in vs.items() if v["category"] == c)))
        for nm in shows:
            print(f"  {nm}: {json.dumps(vs.get(nm))}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
