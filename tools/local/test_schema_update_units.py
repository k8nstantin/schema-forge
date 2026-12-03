#!/usr/bin/env python3
"""Unit proofs of tools/local/schema_update.py's parts that need no server (the whole circle on containers is
tools/local/test_schema_update.py):

  1. a copy is made with the store's own collate and ctype, whatever the store's provider: a copy of a copy (ICU,
     collate en_US.UTF-8) is made with --locale=en_US.UTF-8, never C
  3. a locale differing by name alone is allowed only between two systems (the owner's macOS and the image's Linux)
     that sort alike; two copies on one system must have the same provider, collate, ctype and locale
  4. the source is definitions: the loader refuses an ALTER but ENABLE ROW LEVEL SECURITY; the repository's source
     holds none; a service account's password goes into its own CREATE ROLE
  2. the drop prompt reads without echo (a password typed into it by mistake is never shown), takes drop alone, and
     never reads the terminal's echoing input()

  python3 tools/local/test_schema_update_units.py
"""
import builtins
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import schema_update as su  # noqa: E402


def fp(provider, collate, locale):
    return {("database", "template1"): f"owner=dba encoding=UTF8 provider={provider} collate={collate} ctype={collate} locale={locale} "
                                       "icu_rules=- template=true connect=true limit=-1 acl=-"}


def main():
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {detail}"), flush=True)
        if not ok:
            bad.append(what)

    first = su.initdb_candidates(fp("i", "en_US.UTF-8", "en-US"))[0]
    check("--icu-locale=en-US" in first and "--locale=en_US.UTF-8" in first,
          "1. a copy of an ICU store keeps its collate and ctype (en_US.UTF-8), not C", first)
    first = su.initdb_candidates(fp("c", "en_US.UTF-8", "-"))[0]
    check("--icu-locale=en-US" in first and "--locale=en_US.UTF-8" in first, "1. a copy of a libc store: ICU en-US, its collate kept", first)
    first = su.initdb_candidates(fp("b", "C.UTF-8", "C.UTF-8"))[0]
    check("--builtin-locale=C.UTF-8" in first and "--locale=C.UTF-8" in first, "1. a copy of a builtin store keeps its collate", first)

    linux = ("platform", "version()")
    sorts = ("sorts", "text")
    icu_c = fp("i", "C", "en-US")[("database", "template1")]
    icu_en = fp("i", "en_US.UTF-8", "en-US")[("database", "template1")]
    libc_en = fp("c", "en_US.UTF-8", "-")[("database", "template1")]
    same_os = su.compare({("database", "template1"): icu_en, linux: "Linux", sorts: "x"}, {("database", "template1"): icu_c, linux: "Linux", sorts: "x"}, "before", "tested")
    check(any("template1" in d for d in same_os[0]), "3. two copies on one system with another collate and ctype differ (never named by design)",
          f"differ {same_os[0]}, named {same_os[1]}")
    two_os = su.compare({("database", "template1"): libc_en, linux: "macOS", sorts: "x"}, {("database", "template1"): icu_en, linux: "Linux", sorts: "x"}, "local", "before")
    check(not two_os[0] and any("locale database template1" in n for n in two_os[1]),
          "3. the local store (macOS libc) and its copy (Linux ICU) sorting alike: the locale's name named, by design", f"differ {two_os[0]}")

    sys.path.insert(0, os.path.dirname(HERE))
    from sf import source_loader as sl
    for text, refused, what in (("ALTER TABLE cortex.objects OWNER TO cortex_owner;", True, "an ALTER ... OWNER TO"),
                                ("ALTER TABLE ONLY cortex.objects\n    ADD CONSTRAINT x UNIQUE (id);", True, "an ALTER ... ADD CONSTRAINT"),
                                ("ALTER ROLE x PASSWORD 'p';", True, "an ALTER ROLE"),
                                ("ALTER TABLE cortex.objects ENABLE ROW LEVEL SECURITY;", False, "ENABLE ROW LEVEL SECURITY")):
        check(bool(sl.alters(text)) == refused, f"4. the loader {'refuses' if refused else 'takes'} {what}", f"alters gave {sl.alters(text)}")
    check(len(sl.manifest()) > 0, "4. the source holds no ALTER but row security's: the loader reads it whole")
    check("ALTER" not in sl.roles_sql({"cortex_reader": "p"}) and "cortex_reader WITH" in sl.roles_sql({"cortex_reader": "p"})
          and "PASSWORD 'p';" in sl.roles_sql({"cortex_reader": "p"}), "4. a service account's password goes into its own CREATE ROLE, no ALTER ROLE")

    confirm = getattr(su, "confirm_drop", None)
    check(confirm is not None, "2. the drop prompt is one function, confirm_drop", "schema_update.py has none")
    if confirm:
        asked = []
        real_input = builtins.input
        builtins.input = lambda *a: (_ for _ in ()).throw(AssertionError("input() echoes what is typed"))
        try:
            for typed, want, said in (("drop", True, "drop"), (" DROP ", True, "DROP, spaced"), ("Pw-typed-by-mistake9", False, "a password"), ("", False, "nothing")):
                got = confirm(ask=lambda prompt: asked.append(prompt) or typed)
                check(got is want, f"2. typed {said}: {'goes on' if want else 'refused'}", f"got {got}")
            check(su.confirm_drop.__defaults__[0] is su.getpass.getpass, "2. it reads with getpass, without echo",
                  f"reads with {su.confirm_drop.__defaults__[0]}")
        except AssertionError as e:
            check(False, "2. it never reads with input()", str(e))
        finally:
            builtins.input = real_input
    print(f"{'pass' if not bad else 'FAIL'}  schema update units: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
