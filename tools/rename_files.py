#!/usr/bin/env python3
"""Renames files and every reference to them, so a rename changes names and nothing else. Each OLD=NEW pair (paths from
the repository root) is moved with git mv, then every tracked text file is rewritten:
  - a Rust module (a .rs file under a crate's src/): in that crate's .rs files, `mod old;`, every path segment
    `old::` that is not part of a longer name, and `crate::old`, `super::old` and `self::old`; and anywhere, the
    file's name `old.rs`;
  - a Python module: in every .py file, `from [pkg.]old import` and `import [pkg.]old`, and in a file that imports it
    bare, every `old.` use; a name a program builds (importlib.import_module("old")) is changed by hand;
  - any other file: its name, wherever it stands as a name of its own (8.0.sql is not rewritten inside found-8.0.sql),
    and only when the path written before it, if any, ends the file's own folder. When several renamed files share a
    name (all.py), a bare mention is left as it is and reported as ambiguous.
With --dry-run it prints what it would change and changes nothing. It prints each file it rewrites and how many
references, and refuses a pair whose new path exists or whose old one is not tracked.

  python3 tools/rename_files.py [--dry-run] OLD=NEW [OLD=NEW ...]
  python3 tools/rename_files.py [--dry-run] --from FILE     (one OLD=NEW per line; # starts a comment)
  --references-only rewrites references to files already moved (each NEW tracked), and moves nothing.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def git(*args):
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(f"git {' '.join(args)}: {r.stderr.strip()[:300]}")
    return r.stdout


AMBIGUOUS = []


def name_rule(old, new, shared):
    """A file name standing as a name of its own (not preceded by a name character, '-' or '.', not followed by one),
    rewritten only when the path written before it, if any, ends the old file's own folder: src/types.rs names the
    renamed file, engines/mysql/src/live/catalog.rs another one. When several renamed files share the name (all.py),
    a bare mention could be any of them: it is left as it is and reported."""
    folder = os.path.dirname(old) + "/"
    pattern = re.compile(r"(?<![\w.-])((?:[\w.-]+/)*)" + re.escape(os.path.basename(old)) + r"(?![\w])")

    def replace(m):
        prefix = m.group(1)
        # src/types.rs (the folder ends with what is written) and {GH}/blob/main/tools/sf/store_container.py (what is written
        # ends with the folder) name the file; engines/mysql/src/live/catalog.rs does not
        if not (folder.endswith(prefix) or prefix.endswith(folder)):
            return m.group(0)
        if not prefix and shared:
            AMBIGUOUS.append(m.group(0))
            return m.group(0)
        return prefix + os.path.basename(new)

    return pattern, replace


def everywhere(_path, _text):
    return True


def rules(old, new, shared):
    """The rewrites one pair makes: (filter on a file's path and text, pattern, replacement)."""
    out = [(everywhere, *name_rule(old, new, shared))]
    parts = old.split("/")
    if old.endswith(".rs") and "src" in parts:
        crate = "/".join(parts[: parts.index("src") + 1]) + "/"
        a, b = os.path.basename(old)[:-3], os.path.basename(new)[:-3]
        in_crate = lambda p, _t, c=crate: p.startswith(c) and p.endswith(".rs")
        out.append((in_crate, re.compile(r"\bmod\s+" + a + r"\s*;"), f"mod {b};"))
        # not after another path segment: std::error::Error is not the crate's module error
        out.append((in_crate, re.compile(r"(?<![\w:])" + a + r"::"), f"{b}::"))
        out.append((in_crate, re.compile(r"\b(crate|super|self)::" + a + r"\b"), r"\1::" + b))
    if old.endswith(".py") and not shared:
        # a Python module: `from [pkg.]old import`, `import [pkg.]old`, and where it is imported bare, `old.` uses
        a, b = os.path.basename(old)[:-3], os.path.basename(new)[:-3]
        is_py = lambda p, _t: p.endswith(".py")
        # imported bare under its old name or, once moved, its new one (the file's text as it was read, before the
        # import line itself is rewritten)
        imports_bare = lambda p, t, a=a, b=b: p.endswith(".py") and re.search(
            r"(?m)^\s*import\s+(?:" + a + "|" + b + r")\b", t) is not None
        out.append((is_py, re.compile(r"\bfrom\s+((?:\w+\.)*)" + a + r"(?=\s+import\b)"), r"from \g<1>" + b))
        out.append((is_py, re.compile(r"(?m)^(\s*)import\s+((?:\w+\.)*)" + a + r"\b"), r"\g<1>import \g<2>" + b))
        out.append((imports_bare, re.compile(r"(?<![\w.])" + a + r"\."), b + "."))
    return out


def main(argv):
    dry = "--dry-run" in argv
    references_only = "--references-only" in argv
    argv = [a for a in argv if a not in ("--dry-run", "--references-only")]
    if argv[:1] == ["--from"] and len(argv) == 2:
        with open(argv[1], encoding="utf-8") as f:
            argv = [line.strip() for line in f if line.strip() and not line.startswith("#")]
    pairs = [a.split("=", 1) for a in argv]
    if not pairs or any(len(p) != 2 for p in pairs):
        raise SystemExit(__doc__)
    tracked = set(git("ls-files").splitlines())
    for old, new in pairs:
        if references_only:
            if new not in tracked:
                raise SystemExit(f"refused  {new} is not tracked: --references-only rewrites references to files moved already")
        elif old not in tracked:
            raise SystemExit(f"refused  {old} is not tracked")
        elif os.path.exists(os.path.join(ROOT, new)):
            raise SystemExit(f"refused  {new} exists")
    names = [os.path.basename(old) for old, _ in pairs]
    every = [r for old, new in pairs for r in rules(old, new, names.count(os.path.basename(old)) > 1)]
    moved = {old: new for old, new in pairs}
    total = 0
    for path in sorted(tracked):
        full = os.path.join(ROOT, path)
        if not os.path.isfile(full):
            continue
        try:
            with open(full, encoding="utf-8") as f:
                text = f.read()
        except UnicodeDecodeError:
            continue
        after, count = text, 0
        target = moved.get(path, path)
        for applies, pattern, replacement in every:
            if applies(path, text) or applies(target, text):
                before = after
                after, n = pattern.subn(replacement, after)
                count += n if after != before else 0
        if after != text:
            total += count
            print(f"{'would rewrite' if dry else 'rewrote'}  {path}: {count}")
            if not dry:
                with open(full, "w", encoding="utf-8") as f:
                    f.write(after)
    for old, new in [] if references_only else pairs:
        print(f"{'would move' if dry else 'moved'}  {old} -> {new}")
        if not dry:
            os.makedirs(os.path.dirname(os.path.join(ROOT, new)), exist_ok=True)
            git("mv", old, new)
    for name in sorted(set(AMBIGUOUS)):
        print(f"ambiguous  {name}: written bare {AMBIGUOUS.count(name)} times, and several renamed files bear it; left as is")
    print(f"{len(pairs)} files, {total} references")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
