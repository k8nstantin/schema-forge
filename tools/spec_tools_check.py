#!/usr/bin/env python3
"""The tools against the spec: every tool in tools/ (a program with a usage line, run as python3 tools/...) named by
the spec (specs/spec_root.xml, specs/build_rules.xml, specs/agent_brief.xml: a decision's where=, the tools list, a
rule's breach), so the spec says what proves or does what; and every tool the spec names there. A module the tools
import (tools/sf/, a package's __init__) is no tool and is left out. Read only.

  python3 tools/spec_tools_check.py
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPECS = ("specs/spec_root.xml", "specs/build_rules.xml", "specs/agent_brief.xml")


def main():
    files = subprocess.run(["git", "ls-files", "--cached", "--others", "--exclude-standard", "tools"], cwd=ROOT,
                           capture_output=True, text=True).stdout.split()
    tools = sorted(f for f in files if f.endswith(".py") and not f.startswith("tools/sf/") and os.path.basename(f) != "__init__.py"
                   and "python3 " + f in open(os.path.join(ROOT, f), encoding="utf-8").read())
    def first_sentence(t):
        """A tool's own first sentence: its description cut at a full stop or a colon outside any parentheses."""
        text = open(os.path.join(ROOT, t), encoding="utf-8").read()
        m = re.search(r'"""(.*?)(?:\n\n|""")', text, re.S)
        para = " ".join((m.group(1) if m else "").split())
        depth, cut = 0, len(para)
        for i, ch in enumerate(para):
            depth += (ch == "(") - (ch == ")")
            if depth == 0 and ch in ".:" and (i + 1 == len(para) or para[i + 1] == " "):
                cut = i
                break
        return para[:cut]

    if "--registry" in sys.argv[1:]:
        # the spec's registry of tools, each with its own first sentence (the tool keeps the whole)
        for t in tools:
            first = first_sentence(t).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")
            print(f'      <tool path="{t}">{first}</tool>')
        return 0
    spec = "\n".join(open(os.path.join(ROOT, s), encoding="utf-8").read() for s in SPECS)
    named = set(re.findall(r"tools/[\w/]+\.py", spec))
    # the registry: specs/spec_root.xml's <tools>, every tool once, each with what it is for
    import xml.etree.ElementTree as ET
    entries = {t.get("path"): " ".join("".join(t.itertext()).split())
               for t in ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot().iter("tool")}
    listed = [t.get("path") for t in ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot().iter("tool")]
    twice = sorted({t for t in listed if listed.count(t) > 1})
    unnamed = [t for t in tools if t not in listed]
    gone = sorted(t for t in listed if not os.path.exists(os.path.join(ROOT, t)))
    # the registry says what each tool is for in the tool's own words: a tool reworded without the spec is a finding
    drift = sorted(t for t in tools if t in entries and entries[t] != first_sentence(t))
    # a tool the spec names as planned, or as removed, is not one it says is there
    def said_absent(n):
        return any(re.search(r"(planned|removed)", spec[max(0, i - 80):i + len(n) + 80]) for i in [m.start() for m in re.finditer(re.escape(n), spec)])
    missing = sorted(n for n in named if not os.path.exists(os.path.join(ROOT, n)) and not said_absent(n))
    print(f"  {len(tools)} tools in tools/ (each with a usage line); the registry lists {len(listed)}; the spec names {len(named)} tool paths")
    for t in unnamed:
        print(f"  NOT  {t}: a tool the spec's registry (specs/spec_root.xml <tools>) does not list")
    for t in gone:
        print(f"  NOT  {t}: in the registry, not in the repository")
    for t in twice:
        print(f"  NOT  {t}: listed twice")
    for n in missing:
        print(f"  NOT  {n}: named by the spec as there, not in the repository (write it as planned, or as removed, if it is)")
    for t in drift:
        print(f"  NOT  {t}: the registry says \"{entries[t][:120]}\", the tool \"{first_sentence(t)[:120]}\" (--registry writes it)")
    bad = len(unnamed) + len(gone) + len(twice) + len(missing) + len(drift)
    print(f"{'pass' if not bad else 'FAIL'}  the tools against the spec: {len(unnamed)} unlisted, {len(gone)} listed but gone, "
          f"{len(twice)} twice, {len(missing)} named but missing, {len(drift)} saying otherwise than the tool")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
