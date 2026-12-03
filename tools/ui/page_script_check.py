#!/usr/bin/env python3
"""Checks the syntax of every inline <script> of an HTML page with node --check, so a page whose script cannot parse
(and so draws nothing) is caught before it is published. Prints each script's verdict, and for a failure node's
message with the line in the page.

  python3 tools/ui/page_script_check.py PAGE.html
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

SCRIPT = re.compile(r"<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>", re.S | re.I)


def main(argv):
    if len(argv) != 1:
        print(__doc__)
        return 2
    node = shutil.which("node")
    if not node:
        print("FAIL  node is not installed; it is what checks the syntax")
        return 1
    page = open(argv[0], encoding="utf-8").read()
    bad = 0
    for n, m in enumerate(SCRIPT.finditer(page), 1):
        start_line = page.count("\n", 0, m.start(1)) + 1
        with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False) as f:
            f.write(m.group(1))
            path = f.name
        try:
            r = subprocess.run([node, "--check", path], capture_output=True, text=True)
        finally:
            os.unlink(path)
        if r.returncode == 0:
            print(f"pass  script {n} (page line {start_line})")
            continue
        bad += 1
        err = r.stderr
        lm = re.search(r":(\d+)\n", err)
        where = f", page line {start_line + int(lm.group(1)) - 1}" if lm else ""
        print(f"FAIL  script {n} (page line {start_line}{where})")
        print("\n".join("      " + x for x in err.strip().splitlines()[:8]))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
