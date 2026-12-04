#!/usr/bin/env python3
"""Starts the app for the owner to open: axon (schema-forge serve) on the owner's store, and the UI's development
server, which passes /api to axon. Prints the address to open and runs until stopped (Ctrl+C stops both). axon reads
as cortex_reader, keeps connection tests as cortex_service and saves connections as each engine's own account
(engine_mysql_service), their passwords from the accounts file.

  python3 tools/app/app_preview.py [--port 7878] [--ui-port 5173]
"""
import os
import shutil
import signal
import subprocess
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ARGS = sys.argv[1:]
BIN = os.path.join(ROOT, "target", "debug", "schema-forge")


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


def wait(url, proc, what):
    for _ in range(150):
        if proc.poll() is not None:
            raise SystemExit(f"FAIL  {what} stopped (exit {proc.returncode})")
        try:
            urllib.request.urlopen(url, timeout=2)
            return
        except Exception:
            time.sleep(0.2)
    raise SystemExit(f"FAIL  {what} did not answer at {url}")


def main():
    if not os.path.exists(BIN):
        raise SystemExit(f"FAIL  {BIN} is not built: python3 tools/app/app_build.py")
    port, ui_port = arg("--port", "7878"), arg("--ui-port", "5173")
    axon = subprocess.Popen([BIN, "serve", "--port", port])
    wait(f"http://127.0.0.1:{port}/api/health", axon, "axon")
    npx = shutil.which("npx")
    ui = subprocess.Popen([npx, "vite", "--host", "127.0.0.1", "--port", ui_port, "--strictPort"], cwd=os.path.join(ROOT, "ui"),
                          env=dict(os.environ, SF_API=f"http://127.0.0.1:{port}"))
    wait(f"http://127.0.0.1:{ui_port}/", ui, "the UI")
    print(f"\n  open  http://127.0.0.1:{ui_port}/   (axon on 127.0.0.1:{port}; Ctrl+C stops both)\n", flush=True)
    try:
        while axon.poll() is None and ui.poll() is None:
            time.sleep(0.5)
    except KeyboardInterrupt:
        pass
    finally:
        for p in (ui, axon):
            if p.poll() is None:
                p.send_signal(signal.SIGINT)
                try:
                    p.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    p.kill()
    return 0


if __name__ == "__main__":
    sys.exit(main())
