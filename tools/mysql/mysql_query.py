#!/usr/bin/env python3
"""Runs statements on a fresh MySQL server of one image, in a container dropped after, and prints what each returns,
as the server gives it: for checking on the real server what a design depends on (rule verify-dont-guess, decision
knowledge-proven). --mysqld-help prints the server binary's own `mysqld --verbose --help` instead.

  python3 tools/mysql/mysql_query.py IMAGE --sql "STATEMENT; STATEMENT; ..."
  python3 tools/mysql/mysql_query.py IMAGE --mysqld-help [--grep TEXT]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.server_containers import MySQL  # noqa: E402
from sf.store_container import docker  # noqa: E402


def main(argv):
    if not argv or not ("--sql" in argv or "--mysqld-help" in argv):
        print(__doc__)
        return 2
    image = argv[0]
    with MySQL(image, name="sf-query") as s:
        if "--mysqld-help" in argv:
            r = docker("exec", s.name, "mysqld", "--verbose", "--help")
            text = r.stdout + r.stderr
            want = argv[argv.index("--grep") + 1] if "--grep" in argv else None
            for line in text.splitlines():
                if want is None or want in line:
                    print(line)
            return 0
        statements = [x.strip() for x in argv[argv.index("--sql") + 1].split(";") if x.strip()]
        for st in statements:
            try:
                rows = s.rows([st])
                print(f"> {st}\n" + "\n".join("  " + " | ".join("NULL" if f is None else f for f in r) for r in rows))
            except Exception as e:  # the server's refusal, in its own words
                print(f"> {st}\n  ERROR {str(e)[:400]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
