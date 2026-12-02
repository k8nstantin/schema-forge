#!/usr/bin/env python3
"""Every proof of engine_mysql's schema: it plugs in (tools/mysql/mysql_plugin_load.py). CI runs this on every pull
request.

  python3 tools/mysql/mysql_proofs.py
"""
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    runs = [("load", [os.path.join(HERE, "mysql_plugin_load.py")])]
    results = []
    for name, cmd in runs:
        start = time.time()
        print(f"== {name}", flush=True)
        r = subprocess.run([sys.executable, *cmd])
        results.append((name, r.returncode, time.time() - start))
    print("\n== engine_mysql")
    for name, rc, s in results:
        print(f"  {'pass' if rc == 0 else 'FAIL'}  {name:42} {s:6.1f} s")
    failed = [n for n, rc, _ in results if rc]
    print(f"{'pass' if not failed else 'FAIL'}  engine_mysql: {len(results) - len(failed)} of {len(results)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
