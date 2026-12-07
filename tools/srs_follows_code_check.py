#!/usr/bin/env python3
"""The SRS (the spec, the README and the site) moves with every change, since a change starts in the spec and ends in
the site and the README (the owner, 2026-12-06):

  1. every table and function of the source (schema/schema_load_order.txt) is named with its group, as schema.name
     (cortex, workspace, sonar, ui, insight, knowledge, engine_<engine>), in specs/ or docs/: one named nowhere, or by
     its bare name alone, is a change the SRS missed
  2. a branch that changes the code (schema/, crates/, engines/, tools/, ui/, canvas/) against main changes the spec
     too (specs/spec_root.xml or a docs/*.xml); the README's counts are held to the source by tools/spec_schema_check.py,
     the site to its sources by tools/repository_rules_check.py

  python3 tools/srs_follows_code_check.py              both, against origin/main
  python3 tools/srs_follows_code_check.py --base REF   the change measured against REF
"""
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CODE = ("schema/", "crates/", "engines/", "tools/", "ui/", "canvas/")
# what the tools write from the source, never a change of design on its own
WRITTEN = ("schema/dump/", "schema/schema_load_order.txt")
SPEC = ("specs/spec_root.xml",)


def git(*args):
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def unnamed():
    """Every table and function of the source that no file of specs/ or docs/ names: not as schema.name, and not by its
    own name as a whole word (a doc's list of one schema's tables names them bare); returns (named nowhere, named bare)."""
    text = "\n".join(open(f, encoding="utf-8").read() for f in sorted(glob.glob(os.path.join(ROOT, "specs", "**", "*.xml"), recursive=True)
                                                                    + glob.glob(os.path.join(ROOT, "docs", "*.xml"))))
    out, bare = [], []
    for line in open(os.path.join(ROOT, "schema", "schema_load_order.txt"), encoding="utf-8"):
        # each line a file of schema/, written from it: <schema>/tables/<table>.sql, <schema>/functions/<function>.sql
        p = line.strip()
        parts = p.removeprefix("schema/").split("/")
        if len(parts) == 3 and parts[1] in ("tables", "functions") and p.endswith(".sql"):
            short = parts[2][:-4]
            name = f"{parts[0]}.{short}"
            if re.search(r"(?<![A-Za-z0-9_.])" + re.escape(name) + r"(?![A-Za-z0-9_])", text):
                continue
            if re.search(r"(?<![A-Za-z0-9_])" + re.escape(short) + r"(?![A-Za-z0-9_])", text):
                bare.append(f"{name} ({parts[1][:-1]})")
            else:
                out.append(f"{name} ({parts[1][:-1]})")
    if not text:
        out.append("no spec or doc read")
    return out, bare


def changed(base):
    """The files this branch changes against base (committed since their merge base, and not yet committed)."""
    rc, mb = git("merge-base", "HEAD", base)
    if rc:
        git("fetch", "-q", "origin", "main")
        rc, mb = git("merge-base", "HEAD", base)
    if rc:
        return None
    _, committed = git("diff", "--name-only", mb, "HEAD")
    _, working = git("diff", "--name-only", "HEAD")
    _, untracked = git("ls-files", "--others", "--exclude-standard")
    return sorted({f for f in (committed + "\n" + working + "\n" + untracked).splitlines() if f})


def main():
    base = sys.argv[sys.argv.index("--base") + 1] if "--base" in sys.argv else "origin/main"
    bad = 0
    print("== 1. every table and function of the source named in the spec (specs/ or docs/)")
    missing, bare = unnamed()
    for m in missing:
        print(f"  FAIL  {m}: no spec or doc names it")
    # every table and function belongs to its group, the schema of the source it is in (cortex, workspace, sonar, ui,
    # insight, knowledge, engine_<engine>), and the spec names it with it: a bare name says no group (the owner, 2026-12-06)
    for m in bare:
        print(f"  FAIL  {m}: named only by its own name, never with its group")
    print(f"  {'pass' if not missing and not bare else 'FAIL'}  {len(missing)} of the source's tables and functions named nowhere; {len(bare)} named without their group")
    bad += bool(missing or bare)

    print(f"== 2. a change of the code changes the spec too (against {base})")
    files = changed(base)
    if files is None:
        print(f"  FAIL  no merge base with {base}: fetch it (CI checks out with fetch-depth 0)")
        return 1
    code = [f for f in files if f.startswith(CODE) and not f.startswith(WRITTEN)]
    spec = [f for f in files if f in SPEC or (f.startswith("docs/") and f.endswith(".xml"))]
    if code and not spec:
        print(f"  FAIL  {len(code)} file(s) of code changed and no spec: {', '.join(code[:8])}{' ...' if len(code) > 8 else ''}")
        print("        write the change into specs/spec_root.xml (its decision) or its docs/*.xml, then the README and python3 tools/build_site.py")
        bad += 1
    else:
        print(f"  pass  {len(code)} file(s) of code changed, {len(spec)} of the spec changed with them")
    print(f"{'pass' if not bad else 'FAIL'}  the SRS follows the code: {bad} finding(s)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
