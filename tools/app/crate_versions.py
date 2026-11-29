#!/usr/bin/env python3
"""The newest release of each crate on crates.io, read on the day (rule no-guess: a crate's version from crates.io on
the day of the build, pinned exactly and cited in the commit message). A crate written name@series keeps to that
series (axum@0.8 is the newest 0.8.x). Yanked and pre-releases are left out. Prints each as name = "version", with
its licence and the day it was published, ready to pin.

  python3 tools/app/crate_versions.py axum@0.8 tower-http utoipa rust-embed
"""
import json
import sys
import urllib.request

API = "https://crates.io/api/v1/crates/{}/versions"
# crates.io asks every client for a User-Agent; a generic one, naming no person
AGENT = "schema-forge-build-tools (crate version check)"


def versions(name):
    req = urllib.request.Request(API.format(name), headers={"User-Agent": AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)["versions"]


def key(num):
    return tuple(int(p) for p in num.split("+")[0].split("."))


def main():
    names = sys.argv[1:]
    if not names:
        print(__doc__)
        return 2
    bad = 0
    for arg in names:
        name, _, series = arg.partition("@")
        try:
            found = [v for v in versions(name)
                     if not v["yanked"] and "-" not in v["num"] and (not series or v["num"].startswith(series + "."))]
        except OSError as e:
            print(f"FAIL  {name}: {e}")
            bad += 1
            continue
        if not found:
            print(f"FAIL  {name}: no release{' in ' + series if series else ''}")
            bad += 1
            continue
        newest = max(found, key=lambda v: key(v["num"]))
        print(f'{name} = "{newest["num"]}"   # {newest.get("license")}, published {newest["created_at"][:10]}')
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
