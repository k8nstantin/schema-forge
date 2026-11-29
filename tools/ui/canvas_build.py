#!/usr/bin/env python3
"""The canvas (task SF-158, steps 6 and 7), built and checked, the only way npm is run here (lesson agent-without-tools):

  --versions   the newest release on npm of each package the canvas may use, with its licence (rule no-guess)
  --install    npm ci: the packages exactly as canvas/package-lock.json pins them
  --relock     canvas/package-lock.json written afresh, from no node_modules: npm leaves the other platforms' optional
               packages out of a lock written over an installed tree (a Mac's lock then lacks Linux's lightningcss,
               and CI's build fails); commit the lock it writes
  --types      canvas/src/api.ts generated from the server's OpenAPI (schema-forge openapi) by openapi-typescript
  --api-check  the generated types compared with the committed file: a difference fails (the gate api-types)
  --check      TypeScript checks every file (tsc --noEmit)
  --test       the canvas's unit tests, on Node's own test runner
  --build      the canvas built into canvas/dist, which the binary embeds

With no option it runs install, types, check, test and build, in that order.

  python3 tools/ui/canvas_build.py [--versions] [--relock] [--install] [--types] [--api-check] [--check] [--test] [--build]
"""
import glob
import json
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CANVAS = os.path.join(ROOT, "canvas")
# the packages the task file allows, and React's types (the owner, 2026-11-29); TypeScript kept to 5, the range
# openapi-typescript declares as its peer
PACKAGES = ["vite", "react", "react-dom", "typescript@^5", "openapi-typescript", "@playwright/test", "@types/react",
            "@types/react-dom"]
LICENCES = {"MIT", "Apache-2.0", "BSD-2-Clause", "BSD-3-Clause", "ISC"}


def run(label, cmd, cwd=CANVAS, capture=False):
    print(f"== {label}: {' '.join(cmd)}", flush=True)
    r = subprocess.run(cmd, cwd=cwd, capture_output=capture, text=True)
    print(f"  {'pass' if r.returncode == 0 else 'FAIL'}  {label}", flush=True)
    return r


def versions():
    node = subprocess.run(["node", "--version"], capture_output=True, text=True).stdout.strip()
    print(f"  node here: {node}")
    bad = 0
    for p in PACKAGES:
        r = subprocess.run(["npm", "view", p, "version", "license", "peerDependencies", "engines", "--json"], capture_output=True, text=True)
        if r.returncode:
            print(f"FAIL  {p}: {r.stderr.strip()[:200]}")
            bad += 1
            continue
        info = json.loads(r.stdout)
        # a range answers every release in it, oldest first: the newest is the last
        info = info[-1] if isinstance(info, list) else info
        licence = info.get("license")
        ok = licence in LICENCES
        print(f'  {"pass" if ok else "FAIL"}  "{p}": "{info.get("version")}"   # {licence}; peers {info.get("peerDependencies") or "-"}; engines {info.get("engines") or "-"}')
        bad += 0 if ok else 1
    return bad


def openapi():
    """The server's OpenAPI document, from the binary: it needs no store."""
    r = subprocess.run(["cargo", "run", "--quiet", "--locked", "--bin", "schema-forge", "--", "openapi"], cwd=ROOT,
                       capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(f"FAIL  schema-forge openapi: {r.stderr.strip()[-800:]}")
    return r.stdout


def types(out):
    spec = os.path.join(CANVAS, "openapi.json")
    with open(spec, "w", encoding="utf-8") as f:
        f.write(openapi())
    r = run("api types", ["npx", "--no-install", "openapi-typescript", "openapi.json", "--output", out])
    os.remove(spec)
    return r.returncode


def main():
    if not shutil.which("npm"):
        print("FAIL  npm is not installed here: Node 22 or newer builds the canvas")
        return 1
    args = sys.argv[1:] or ["--install", "--types", "--check", "--test", "--build"]
    for a in args:
        if a == "--versions":
            if versions():
                return 1
        elif a == "--relock":
            shutil.rmtree(os.path.join(CANVAS, "node_modules"), ignore_errors=True)
            lock = os.path.join(CANVAS, "package-lock.json")
            if os.path.exists(lock):
                os.remove(lock)
            if run("install afresh", ["npm", "install"]).returncode:
                return 1
        elif a == "--install":
            cmd = ["npm", "ci"] if os.path.exists(os.path.join(CANVAS, "package-lock.json")) else ["npm", "install"]
            if run("install", cmd).returncode:
                return 1
        elif a == "--types":
            if types("src/api.ts"):
                return 1
        elif a == "--api-check":
            if types("api.generated.ts"):
                return 1
            fresh = os.path.join(CANVAS, "api.generated.ts")
            same = open(fresh, encoding="utf-8").read() == open(os.path.join(CANVAS, "src", "api.ts"), encoding="utf-8").read()
            os.remove(fresh)
            print(f"  {'pass' if same else 'FAIL'}  canvas/src/api.ts is what the server's OpenAPI generates")
            if not same:
                print("  run python3 tools/ui/canvas_build.py --types and commit canvas/src/api.ts")
                return 1
        elif a == "--check":
            if run("typescript", ["npx", "--no-install", "tsc", "--noEmit"]).returncode:
                return 1
        elif a == "--test":
            tests = sorted(os.path.relpath(p, CANVAS) for p in glob.glob(os.path.join(CANVAS, "src", "**", "*.test.ts"), recursive=True))
            if run("unit tests", ["node", "--test", "--experimental-strip-types", *tests]).returncode:
                return 1
        elif a == "--build":
            if run("build", ["npx", "--no-install", "vite", "build"]).returncode:
                return 1
        else:
            print(__doc__)
            return 2
    print("pass  canvas")
    return 0


if __name__ == "__main__":
    sys.exit(main())
