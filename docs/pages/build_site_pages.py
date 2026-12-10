"""Builds the product's website from the repository: python3 docs/pages/build_site_pages.py. Writes site/, its pages linking each
other by relative paths so any domain serves it (GitHub Pages publishes it from main); fails when a diagram's layout
breaks (an arrow through a box, two arrows crossing, labels overlapping)."""
import importlib, os, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import page_shared
made = []
_init = page_shared.Svg.__init__
def _track(self, *a, **k):
    _init(self, *a, **k); made.append(self)
page_shared.Svg.__init__ = _track
here = os.path.dirname(os.path.abspath(__file__))
site = os.path.join(here, "..", "..", "site")
# each page's module and the key of the page it writes (page_shared.FILES)
PAGES = {"landing_page": "site", "home_page": "home", "how_it_works_page": "how","architecture_page": "architecture", "engines_page": "engines",
         "database_page": "database","build_spec_page": "build-spec",
         "agent_brief_page": "contribute", "resume_page": "resume"}
os.makedirs(site, exist_ok=True)
for name, key in PAGES.items():
    mod = importlib.import_module(name)
    open(os.path.join(site, page_shared.FILES[key]), "w", encoding="utf-8").write(mod.HTML)
docs = importlib.import_module("doc_pages")
for old in os.listdir(site):
    if old.startswith("doc-") and old.endswith(".html") and old not in docs.PAGES:
        os.remove(os.path.join(site, old))
for file, html in docs.PAGES.items():
    open(os.path.join(site, file), "w", encoding="utf-8").write(html)
shutil.copy(os.path.join(here, "favicon.svg"), os.path.join(site, "favicon.svg"))
os.makedirs(os.path.join(site, "screenshots"), exist_ok=True)
shots = os.path.join(here, "..", "screenshots")
for shot_file in ("table-and-turn.jpg", "neighbourhood-graph.jpg"):  # only the screenshots a page shows are published
    shutil.copy(os.path.join(shots, shot_file), os.path.join(site, "screenshots", shot_file))
resume = sys.modules["resume_page"]  # the resume's own brief for a visitor's agent
open(os.path.join(site, "resume.xml"), "w", encoding="utf-8").write(resume.RESUME_XML.replace("%SITE%", page_shared.SITE_URL))
open(os.path.join(site, "resume.json"), "w", encoding="utf-8").write(resume.RESUME_JSON)  # the same record, for download
open(os.path.join(site, "resume.txt"), "w", encoding="utf-8").write(resume.RESUME_TEXT)
open(os.path.join(site, "resume.pdf"), "wb").write(resume.RESUME_PDF)
brief = sys.modules["agent_brief_page"]
open(os.path.join(site, "llms.txt"), "w", encoding="utf-8").write(brief.LLMS_TXT)
open(os.path.join(site, "agents.xml"), "w", encoding="utf-8").write(brief.AGENTS_XML)
top = os.path.join(here, "..", "..")
open(os.path.join(top, "AGENTS.md"), "w", encoding="utf-8").write(brief.AGENT_FILE)
open(os.path.join(top, "CLAUDE.md"), "w", encoding="utf-8").write(brief.CLAUDE_MD)
open(os.path.join(top, ".github", "copilot-instructions.md"), "w", encoding="utf-8").write(brief.AGENT_FILE)
bad = [(s.label, s.check()) for s in made if s.check()]
for label, problems in bad:
    print(f"layout: {label[:70]}", *problems, sep="\n  ")
print(f"{len(made)} diagrams, {len(bad)} with layout problems; site written")
sys.exit(1 if bad else 0)
