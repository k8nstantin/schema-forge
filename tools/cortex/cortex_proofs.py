#!/usr/bin/env python3
"""Every proof of the cortex, in order, each in its own fresh containers: load, ids, dump, history, privileges, samples,
the installer (tools/local/test_install.py: a fresh install, --fresh, and drift caught; there is no upgrade, decision
no-migrations-ever), and ui, the first feature (tools/ui/ui_plugin_load.py).
CI runs this on every pull request; the same command runs here.

  python3 tools/cortex/cortex_proofs.py
"""
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
# each proof, in order, and its file under tools/
TOOLS = {"load": "cortex/cortex_load_proof.py", "ids": "cortex/uuid_v7_ids_proof.py",
         "history": "cortex/turn_history_proof.py", "refusals": "cortex/object_refusals_proof.py",
         "connections": "cortex/connections_refusals_proof.py", "sonar": "cortex/sonar_store_proof.py",
         "privileges": "cortex/least_privilege_proof.py", "samples": "cortex/shared_model_samples_proof.py",
         "lock": "local/installed_schema_lock.py", "install": "local/test_install.py", "ui": "ui/ui_plugin_load.py",
         "insight": "insight/insight_plugin_load.py"}


def main():
    results = []
    for t, file in TOOLS.items():
        start = time.time()
        print(f"== tools/{file}", flush=True)
        r = subprocess.run([sys.executable, os.path.join(os.path.dirname(HERE), file)])
        results.append((t, r.returncode, time.time() - start))
    print("\n== the cortex")
    for t, rc, s in results:
        print(f"  {'pass' if rc == 0 else 'FAIL'}  {t:11} {s:6.1f} s")
    failed = [t for t, rc, _ in results if rc]
    print(f"{'pass' if not failed else 'FAIL'}  cortex: {len(TOOLS) - len(failed)} of {len(TOOLS)} tools")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
