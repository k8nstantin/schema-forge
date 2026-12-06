#!/usr/bin/env python3
"""The proof of tools/srs_follows_code_check.py, on planted defects in a throwaway worktree of this checkout: a clean
tree passes; a table the spec names only by its bare name fails, named; a change of the code with no change of the spec
fails, named. Nothing of the checkout itself is touched.

  python3 tools/test_srs_follows_code_check.py
"""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def git(cwd, *args):
    return subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True)


def check(cwd):
    r = subprocess.run([sys.executable, os.path.join(cwd, "tools", "srs_follows_code_check.py"), "--base", "HEAD"], cwd=cwd, capture_output=True, text=True)
    return r.returncode, r.stdout


def main():
    bad = []

    def expect(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {detail[-600:]}"), flush=True)
        if not ok:
            bad.append(what)

    tmp = tempfile.mkdtemp(prefix="srs-proof-")
    work = os.path.join(tmp, "tree")
    try:
        r = git(ROOT, "worktree", "add", "--detach", work, "HEAD")
        if r.returncode:
            print(f"FAIL  no worktree: {r.stderr.strip()}")
            return 1
        rc, out = check(work)
        expect(rc == 0, "the tree as committed passes", out)

        # 1. a table named only by its bare name: knowledge.hops written as hops
        doc = os.path.join(work, "docs", "engine_knowledge.xml")
        text = open(doc, encoding="utf-8").read()
        open(doc, "w", encoding="utf-8").write(text.replace("knowledge.hops", "hops"))
        rc, out = check(work)
        expect(rc == 1 and "knowledge.hops (table): named only by its own name" in out, "a table named only by its bare name fails, named", out)
        open(doc, "w", encoding="utf-8").write(text)

        # 2. a change of the code with no change of the spec
        tool = os.path.join(work, "tools", "srs_follows_code_check.py")
        open(tool, "a", encoding="utf-8").write("\n# a planted change\n")
        rc, out = check(work)
        expect(rc == 1 and "file(s) of code changed and no spec" in out and "tools/srs_follows_code_check.py" in out,
               "a change of the code with no change of the spec fails, named", out)

        # 2b. the same change with the spec changed passes
        spec = os.path.join(work, "docs", "reading_a_source.xml")
        s = open(spec, encoding="utf-8").read()
        open(spec, "w", encoding="utf-8").write(s.replace("</doc>", "<!-- planted -->\n</doc>"))
        rc, out = check(work)
        expect(rc == 0, "the same change with the spec changed passes", out)
    finally:
        git(ROOT, "worktree", "remove", "--force", work)
        shutil.rmtree(tmp, ignore_errors=True)
    print(f"{'pass' if not bad else 'FAIL'}  the SRS check's proof: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
