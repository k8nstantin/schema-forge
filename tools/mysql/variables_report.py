#!/usr/bin/env python3
"""Reports on a tools/mysql/variables_harvest.py file: for each server, how the runtime probe ended (settable, read
only, or refused for another reason, with the server's own messages grouped by their shape and counted), and the
variables per category; --show NAME prints one variable's whole record on every server.

  python3 tools/mysql/variables_report.py FILE [--show NAME ...] [--members] [--same-as FILE2] [--compact OUT [--varies FILE2]]
  python3 tools/mysql/variables_report.py FILE --diff mysql:5.7 mysql:8.4 [--varies FILE2]   (added, removed, defaults, scope, settability)
  python3 tools/mysql/variables_report.py FILE --counts   (exact totals per release: runtime, restart, not settled, scope)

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
    if "--counts" in argv:  # exact totals per release, each by one stated definition
        print("release  total  runtime  runtime-global  runtime-session-only  restart  restart+PERSIST_ONLY  restart-config-only  restart-PO-null  restart-PO-not-tried  not-settled  scope g/s/both/unknown")
        for image, h in sorted(data.items()):
            vs = list(h["variables"].values())
            g_ok = [v for v in vs if v.get("set_global") is True]
            s_only = [v for v in vs if v.get("set_session") is True and v.get("set_global") is not True]
            runtime = len(g_ok) + len(s_only)
            ro = [v for v in vs if v.get("set_global") is not True and v.get("set_session") is not True
                  and any(isinstance(v.get(k), dict) and "read only" in v[k]["message"] for k in ("set_global", "set_session"))]
            po = sum(1 for v in ro if v.get("persist_only") is True)
            cfg = sum(1 for v in ro if isinstance(v.get("persist_only"), dict) and "non persistent" in v["persist_only"]["message"])
            po_null = sum(1 for v in ro if isinstance(v.get("persist_only"), dict) and "NULL" in v["persist_only"]["message"])
            po_none = sum(1 for v in ro if "persist_only" not in v)
            assert po + cfg + po_null + po_none == len(ro)
            if "--list" in argv and po_none and image != "mysql:5.7":
                names = sorted(n for n, v in h["variables"].items() if v in ro and "persist_only" not in v)
                print(f"  {h['version'][0]} PERSIST_ONLY not tried: " + "; ".join(
                    f"{n} (SET GLOBAL: {h['variables'][n]['set_global']['message'] if isinstance(h['variables'][n].get('set_global'), dict) else h['variables'][n].get('set_global')})" for n in names))
            unsettled = len(vs) - runtime - len(ro)
            sc = Counter(v["scope"] for v in vs)
            assert runtime + len(ro) + unsettled == len(vs)
            print(f"{h['version'][0]:7}  {len(vs):5}  {runtime:7}  {len(g_ok):14}  {len(s_only):20}  {len(ro):7}  {po:20}  {cfg:19}  {po_null:15}  {po_none:20}  {unsettled:11}  "
                  f"{sc['global']}/{sc['session']}/{sc['both']}/{sc['unknown']}")
        print("\nruntime: SET GLOBAL or SET SESSION of it to its own value was accepted on a fresh server of the release; "
              "runtime-global: SET GLOBAL accepted; runtime-session-only: SET SESSION accepted, SET GLOBAL not; restart: neither "
              "accepted, the server answered read only; restart+PERSIST_ONLY: of those, SET PERSIST_ONLY accepted (8.0 and later); "
              "restart-config-only: of those, refused as a non persistent read only variable (the config file and a restart only); "
              "restart-PO-null: of those, PERSIST_ONLY refused because the value is NULL (untested, not a refusal of the variable); "
              "restart-PO-not-tried: of those, PERSIST_ONLY not tried (5.7 has none; a session-only read-only variable is not probed); "
              "not-settled: refused for another reason (its value is NULL); every count adds up to the total")
        return 0
    if "--diff" in argv:  # two versions of one harvest compared: added, removed, and what changed of the rest
        i = argv.index("--diff")
        a, b = argv[i + 1], argv[i + 2]
        va, vb = data[a]["variables"], data[b]["variables"]
        # --varies FILE2: a second harvest; a value that differs between two fresh servers of one version is the
        # server's own (its name, uuid, files named after it, the time), not a difference between versions
        own = set()
        if "--varies" in argv:
            second = json.load(open(argv[argv.index("--varies") + 1]))
            for image in (a, b):
                s = second.get(image, {}).get("variables", {})
                own |= {n for n, v in data[image]["variables"].items() if n in s and (s[n].get("global"), s[n].get("session")) != (v.get("global"), v.get("session"))}
        settable = lambda v: "runtime" if v.get("set_global") is True or v.get("set_session") is True else "restart"
        added, removed, both = sorted(set(vb) - set(va)), sorted(set(va) - set(vb)), sorted(set(va) & set(vb))
        print(f"{a} {data[a]['version'][0]} -> {b} {data[b]['version'][0]}: {len(va)} -> {len(vb)} variables; "
              f"{len(added)} added, {len(removed)} removed, {len(both)} in both")
        for title, names in (("added", added), ("removed", removed)):
            print(f"\n== {title} ({len(names)})")
            for n in names:
                print(f"  {n}  [{(vb if title == 'added' else va)[n]['category']}]")
        changes = {"default": [], "scope": [], "settable": []}
        for n in both:
            x, y = va[n], vb[n]
            if n not in own and not (x.get("varies") or y.get("varies")) and (x.get("global"), x.get("session")) != (y.get("global"), y.get("session")):
                changes["default"].append(f"  {n}: {x.get('global')!r} -> {y.get('global')!r}" + ("" if x.get("global") is not None else f" (session {x.get('session')!r} -> {y.get('session')!r})"))
            if x["scope"] != y["scope"] and "unknown" not in (x["scope"], y["scope"]):
                changes["scope"].append(f"  {n}: {x['scope']} -> {y['scope']}")
            if settable(x) != settable(y):
                changes["settable"].append(f"  {n}: {settable(x)} -> {settable(y)}")
        for title, lines in changes.items():
            print(f"\n== {title} changed ({len(lines)})")
            print("\n".join(lines))
        if own:
            print(f"\n== left out: each server's own, differing between two fresh servers of one version ({len(own)})\n  " + ", ".join(sorted(own)))
        return 0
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
