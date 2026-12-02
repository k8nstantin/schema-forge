"""Renders specs/agent_brief.xml, with specs/spec_root.xml and specs/build_rules.xml, as the brief coding agents read (agents.xml), its
index (llms.txt), the repository's agent files (pointers to it) and the Contribute page people read. Every word of the brief is in specs/agent_brief.xml; every name
and address is a parameter; this file only lays them out."""
import glob
import os
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape as xesc, quoteattr as qa
from page_shared import BRANCH, PRODUCT, RAW_URL, REPO, REPO_URL, SITE_URL, Svg, e, links, page, task_title

L = links()
root = ET.parse(f"{REPO}/specs/spec_root.xml").getroot()
rules = ET.parse(f"{REPO}/specs/build_rules.xml").getroot()
brief = ET.parse(f"{REPO}/specs/agent_brief.xml").getroot()


def flat(el):
    return " ".join("".join(el.itertext()).split()) if el is not None else ""


def fill(text):
    """The brief's text with its parameters filled in."""
    return (text.replace("%PRODUCT%", PRODUCT).replace("%SITE%", SITE_URL).replace("%REPO%", REPO_URL)
            .replace("%BRANCH%", BRANCH))


def said(path):
    return fill(flat(brief.find(path)))


def href(path):
    if not path:
        return ""
    if path.endswith("/") or "<" in path:
        return f"{REPO_URL}/tree/{BRANCH}/{path.split('<')[0].rstrip('/')}"
    return f"{RAW_URL}/{path}"


def link_md(path):
    return f"[{path}]({href(path)})"


# --- the brief, as data -------------------------------------------------------------------------------------------------
identity, purpose = flat(root.find("identity/product")), flat(root.find("identity/purpose"))
authority = [(a.get("path"), a.get("decides")) for a in root.find("authority") if a.get("path")]
sequence = [t for t in root.find("sequence") if t.tag == "task"]
open_decisions = [(d.get("id"), d.get("closes-before"), flat(d)) for d in root.find("decisions") if d.get("status") == "open"]
rule_list = [(r.get("id"), flat(r.find("text"))) for r in rules.findall("rule")]
authority_paths = {p for p, _ in authority}
docs = sorted(p for p in (os.path.relpath(x, REPO) for x in glob.glob(f"{REPO}/docs/*.xml") + glob.glob(f"{REPO}/engines/*/README.xml")) if p not in authority_paths)
owners = ["schema/cortex/", "schema/ui/"] + sorted(
    os.path.relpath(p, REPO) + "/" for p in glob.glob(f"{REPO}/engines/*/schema"))
method = [(s.get("name"), s.get("short"), fill(flat(s))) for s in brief.find("method").findall("step")]
ways = [(w.get("name"), w.get("kicker"), w.get("title"), fill(flat(w.find("for-agent"))), fill(flat(w.find("for-people"))))
        for w in brief.find("ways").findall("way")]
helping = [fill(flat(d)) for d in brief.find("helping").findall("do")]
architecture = [(p.get("name"), p.get("href") or "",
                 fill(flat(root.find("identity/repository")) if p.get("source") == "repository" else flat(p)))
                for p in brief.find("architecture").findall("part")]
start_steps = [fill(flat(s)) for s in brief.find("start").findall("step")]
first_steps = [(s.get("name"), fill(flat(s))) for s in brief.find("first-steps").findall("step")]
PROMPT = said("prompt")

# what is wanted now: from the sequence (state, file, depends) and the open decisions; a task is done when its state
# says so (tools/objectives_state_check.py holds that state to GitHub's)
built = {t.get("id") for t in sequence if t.get("state") == "done"}
ready = [t for t in sequence if t.get("file") and t.get("id") not in built
         and all(d in built for d in (t.get("depends") or "").split())]
queued = [t for t in sequence if t.get("file") and t.get("id") not in built and t not in ready]
ahead = [t for t in sequence if not t.get("file") and t.get("id") not in built]


def issue(t):
    return f"{REPO_URL}/issues/{t.get('key')[3:]}" if t.get("key") else ""


def task_line(t):
    return task_title(t) + (f" ({t.get('key')})" if t.get("key") else "")


def group_files(g):
    """A reading group's files, each (path, what): from its path, its paths, or its source."""
    if g.get("path"):
        return [(g.get("path"), fill(flat(g)))]
    if g.get("paths"):
        return [(p, "") for p in g.get("paths").split()]
    source = g.get("source")
    if source == "authority":
        return authority
    if source == "sequence":
        return [(t.get("file") or "", task_line(t) + f". {flat(t)}") for t in sequence]
    if source == "guides":
        return [(os.path.relpath(p, REPO), ET.parse(p).getroot().get("for"))
                for p in sorted(glob.glob(f"{REPO}/specs/guides/*.xml"))]
    if source == "docs":
        return [(d, "") for d in docs]
    raise SystemExit(f"specs/agent_brief.xml: group {g.get('name')} has no files")


read = [(g.get("name"), group_files(g)) for g in brief.find("read").findall("group")]

# --- the repository's agent files: a pointer to the brief, never a copy of it ------------------------------------------
NOTE = "<!-- Rendered by docs/pages/build_site_pages.py from specs/agent_brief.xml (agent-file): edit that, never this. -->"
AGENT_FILE = f"# {PRODUCT}\n\n{NOTE}\n\n{said('agent-file')}\n"
CLAUDE_MD = f"{NOTE}\nRead @AGENTS.md first.\n"


# --- agents.xml ---------------------------------------------------------------------------------------------------------
xl = ['<?xml version="1.0" encoding="UTF-8"?>',
      f"<!-- {PRODUCT}: the brief for coding agents, rendered from specs/agent_brief.xml, specs/spec_root.xml and specs/build_rules.xml; "
      "the one brief, as decision xml-for-agents says. -->",
      f"<brief product={qa(PRODUCT)} repository={qa(REPO_URL)} branch={qa(BRANCH)} brief-version={qa(brief.get('version'))} "
      f"root-version={qa(root.get('version'))} date={qa(brief.get('date'))}>",
      f"  <welcome>{xesc(said('welcome'))}</welcome>",
      f"  <intro>{xesc(said('intro'))}</intro>", f"  <if-task-file>{xesc(said('if-task-file'))}</if-task-file>",
      f"  <mission>\n    <product>{xesc(identity)}</product>\n    <purpose>{xesc(purpose)}</purpose>\n  </mission>",
      f"  <architecture>\n    <note>{xesc(said('architecture/note'))}</note>"]
xl += [f"    <part name={qa(n)}" + (f" href={qa(href(h))}" if h else "") + f">{xesc(x)}</part>" for n, h, x in architecture]
xl += ["  </architecture>",
      f"  <wanted>\n    <note>{xesc(said('wanted/note'))}</note>",
      f"    <ready about={qa(said('wanted/ready'))}>"]
xl += [f"      <task id={qa(t.get('id'))} name={qa(t.get('name'))} href={qa(href(t.get('file')))}" + (f" issue={qa(issue(t))}" if issue(t) else "") + f">{xesc(flat(t))}</task>" for t in ready]
xl += ["    </ready>", f"    <queued about={qa(said('wanted/queued'))}>"]
xl += [f"      <task id={qa(t.get('id'))} name={qa(t.get('name'))} href={qa(href(t.get('file')))}/>" for t in queued]
xl += ["    </queued>", f"    <design about={qa(said('wanted/design'))}>"]
xl += [f"      <decision id={qa(i)} closes-before={qa(c)}/>" for i, c, _ in open_decisions]
xl += ["    </design>", f"    <ahead about={qa(said('wanted/ahead'))}>"]
xl += [f"      <task id={qa(t.get('id'))} name={qa(t.get('name'))}>{xesc(flat(t))}</task>" for t in ahead]
xl += ["    </ahead>", f"    <issues href={qa(REPO_URL + '/issues')}>{xesc(said('wanted/issues'))}</issues>", "  </wanted>",
       f"  <first-steps>\n    <note>{xesc(said('first-steps/note'))}</note>"]
xl += [f"    <step name={qa(n)}>{xesc(s)}</step>" for n, s in first_steps]
xl += ["  </first-steps>", "  <start>"]
xl += [f'    <step n="{i}">{xesc(s)}</step>' for i, s in enumerate(start_steps, 1)]
xl += ["  </start>", f"  <method>\n    <note>{xesc(said('method/note'))}</note>"]
xl += [f'    <step n="{i}" name={qa(n)}>{xesc(t)}</step>' for i, (n, _, t) in enumerate(method, 1)]
xl += ["  </method>", "  <ways>"] + [f"    <way name={qa(n)}>{xesc(a)}</way>" for n, _, _, a, _ in ways] + ["  </ways>", "  <read>"]
for i, (group, files) in enumerate(read, 1):
    xl.append(f'    <group n="{i}" name={qa(group)}>')
    for p, w in files:
        attrs = f" path={qa(p)} href={qa(href(p))}" if p else ""
        xl.append(f"      <file{attrs}>{xesc(w)}</file>" if w else f"      <file{attrs}/>")
    xl.append("    </group>")
xl += ["  </read>", f"  <database>{xesc(said('database'))}"]
xl += [f"    <folder path={qa(o)} href={qa(href(o))}/>" for o in owners] + ["  </database>", "  <open>"]
xl += [f"    <decision id={qa(i)} closes-before={qa(c)}>{xesc(t)}</decision>" for i, c, t in open_decisions]
xl += ["  </open>", "  <rules>"] + [f"    <rule id={qa(i)}>{xesc(t)}</rule>" for i, t in rule_list]
xl += ["  </rules>", "  <helping>"] + [f"    <do>{xesc(h)}</do>" for h in helping] + ["  </helping>", "</brief>", ""]
AGENTS_XML = "\n".join(xl)

# --- llms.txt -----------------------------------------------------------------------------------------------------------
lt = [f"# {PRODUCT}", "", f"> {identity}", "",
      f"Start with the brief for coding agents: {SITE_URL}agents.xml. "
      "The files below are the authority.", "", "## Spec", ""]
lt += [f"- [{p}]({href(p)}): {w}" for group, files in read[:2] for p, w in files]
lt += [f"- [{task_title(t)}]({href(t.get('file'))})" for t in sequence if t.get("file")]
lt += ["", "## Authority", ""] + [f"- {link_md(p)}: {d}" for p, d in authority]
lt += ["", "## Docs", ""] + [f"- {link_md(d)}" for d in docs]
LLMS_TXT = "\n".join(lt) + "\n"

# --- the Contribute page ------------------------------------------------------------------------------------------------
g = Svg(1040, 260, "The method every part of the product is built by: a design session writes the task, one agent builds it, gates and a person decide, and the lesson changes the method.")
loop, lesson = method[:-1], method[-1]
for i, (n, short, _) in enumerate(loop):
    g.box(n, 20 + i * 258, 60, 228, 64, n, short, cls="pri" if i < 2 else "box")
for a, b in zip(loop, loop[1:]):
    g.arrow(a[0], b[0], "", cls="ea")
g.box(lesson[0], 406, 176, 228, 56, lesson[0], lesson[1], cls="lg")
g.parts.append('<path d="M890,126 C890,206 700,204 636,204" class="ea" fill="none" marker-end="url(#mka)"/>')
g.parts.append('<path d="M404,204 C200,204 134,200 134,128" class="ea" fill="none" marker-end="url(#mka)"/>')
g.containers = set()
method_svg = g.render()

way_cards = "".join(f'<div class="card"><p class="kicker">{e(k)}</p><h3>{e(t)}</h3><p>{e(p)}</p></div>' for _, k, t, _, p in ways)
build_example = next((t.get("file") for t in sequence if t.get("file") and t.get("key")), "specs/tasks/<file>.xml")
body = f"""
<header class="hero">
  <p class="eyebrow">Contribute</p>
  <h1>Help build %PRODUCT%.</h1>
  <p>Every data system speaks a dialect of the same thing: a SQL schema. %PRODUCT% is being built to read each one into one catalog, convert a schema from one engine to another, and show what a change to one breaks in the others, before it lands. Each database is an engine plugin: MySQL first, then PostgreSQL, then Apache Iceberg.</p>
  <div class="btns"><a class="btn btn-primary" href="#wanted">What is wanted now</a>
  <a class="btn btn-secondary" href="#build">What you would build</a>
  <a class="btn btn-secondary" href="#first">Start small</a>
  <a class="btn btn-secondary" href="%REPO%/discussions">Discussions</a></div>
</header>

<section id="build"><p class="kicker">What you would build</p><h2>The parts of the product, each open to you.</h2>
<div class="cards">
<a class="card" href="{e(L.get('engines', '#'))}"><h3>Engine plugins</h3><p>Each database maps itself once into the shared model: its own tables in the one store, read from a live server and written back exactly as the server writes it. MySQL is being completed first; PostgreSQL and Iceberg follow.</p><span class="go">The engines →</span></a>
<a class="card" href="{e(L.get('engines', '#'))}#families"><h3>Conversion between engines</h3><p>A schema moves from one engine to another through one shared model, never a converter per pair, and every move names each type kept, widened, approximated or lost.</p><span class="go">The families →</span></a>
<a class="card" href="doc-change-across-systems.html"><h3>A change, followed across systems</h3><p>What a change to one schema breaks downstream in the others, worked out before it lands, for the person on the canvas and the agent through MCP alike.</p><span class="go">The design →</span></a>
<a class="card" href="{e(L.get('database', '#'))}"><h3>The store and the canvas</h3><p>One PostgreSQL holds every design, its history and what is known about it; the canvas, being built now, draws it, and every change is checked against your rules.</p><span class="go">The database →</span></a>
</div></section>

<section id="first"><p class="kicker">Start small</p><h2>Start where you are. Mistakes are caught before they land.</h2>
<p class="lede">{e(said('first-steps/note'))}</p>
<div class="cards">{''.join(f'<div class="card"><h3>{e(n[:1].upper() + n[1:])}</h3><p>{e(s)}</p></div>' for n, s in first_steps)}</div>
<p class="lede" style="margin-top:14px">Every merged contribution carries your name, and is thanked in the notes of its release. We keep a <a href="%REPO%/blob/{e(BRANCH)}/CODE_OF_CONDUCT.md">code of conduct</a>: be kind, be patient, assume good intent.</p></section>


<section id="wanted"><p class="kicker">Wanted now</p><h2>What the project needs today.</h2>
<p class="lede">{e(said('wanted/note'))} Everyone may submit a build of a ready task; the maintainer reviews them side by side and merges the best.</p>
<div class="cards">{''.join(f'<a class="card" href="{e(href(t.get("file")))}"><p class="kicker">Ready to build</p><h3>{e(task_line(t))}</h3><p>{e(flat(t))}</p><span class="go">The task file →</span></a>' for t in ready)}
{''.join(f'<a class="card" href="{e(href(t.get("file")))}"><p class="kicker">Queued</p><h3>{e(task_line(t))}</h3><p>{e(flat(t)[:180])}…</p><span class="go">Read ahead →</span></a>' for t in queued)}
</div>
<p class="lede" style="margin-top:14px"><b>Needs a design session:</b> {', '.join(f'<code>{e(i)}</code>' for i, _, _ in open_decisions)}. Bring your view to <a href="%REPO%/discussions">Discussions</a>.</p></section>

<section id="method"><p class="kicker">How work lands</p><h2>A task, one build, a review.</h2>
<p class="lede">{e(said('method/note'))}</p>
<figure>{method_svg}<figcaption>{' '.join(f'<b>{e(n)}</b>: {e(t)}' for n, _, t in method)}</figcaption></figure></section>

<section id="start"><p class="kicker">Step one, for everyone</p><h2>Let your agent read the whole spec.</h2>
<pre class="prompt">{e(PROMPT)}</pre>
<p class="lede">Your agent reads <a href="{e(SITE_URL)}agents.xml">agents.xml</a>, the brief in the method's own format, and follows its links, then explains the project back to you before anything changes. Everything an agent acts on here is XML: the spec, the brief, the guides, every task.</p></section>

<section id="ways"><p class="kicker">Then</p><h2>Three ways in.</h2><div class="cards">{way_cards}</div>
<p class="lede">To build a task, point your agent at its path, in any session; it builds from the files alone, for example:</p>
<pre class="prompt">{e(build_example)}</pre></section>

<section id="reads"><p class="kicker">What your agent reads</p><h2>The whole spec, in the order that makes sense of it.</h2>
<p class="lede">The brief is one file, <a href="%REPO%/blob/{e(BRANCH)}/specs/agent_brief.xml">specs/agent_brief.xml</a>, rendered with the root and the rules on every build, so it never falls behind them.</p>
<div class="cards">{''.join(f'<a class="card" href="{e(href(p))}"><h3>{e(p)}</h3><p>{e(w)}</p><span class="go">Open →</span></a>' for group, files in read[:2] for p, w in files)}
<a class="card" href="{e(href('specs/tasks/'))}"><h3>specs/tasks/</h3><p>One file per task, one branch and one pull request each: {sum(1 for t in sequence if t.get('file'))} written, {sum(1 for t in sequence if not t.get('file'))} still to write.</p><span class="go">Open →</span></a>
</div></section>

<section id="by-hand"><div class="cta"><p class="kicker">Reading first</p><h2>The same design, for people.</h2>
<p class="lede">Every page of this site is drawn from the same files your agent reads.</p>
<div class="btns"><a class="btn btn-primary" href="{e(L.get('home', '#'))}">Start here</a>
<a class="btn btn-outline" href="%REPO%/blob/{e(BRANCH)}/CONTRIBUTING.md">CONTRIBUTING.md</a></div></div></section>
"""
CSS = ".prompt{white-space:pre-wrap;font:14px/1.6 var(--mono);background:var(--surface);border:1.5px solid var(--accent);border-radius:12px;padding:16px 18px;color:var(--ink);overflow-wrap:anywhere}"
sub = " ".join(f'<a href="#{k}">{v}</a>' for k, v in [("build", "What you would build"), ("first", "Start small"), ("wanted", "Wanted now"), ("method", "The method"), ("start", "Start"), ("ways", "Three ways in"), ("reads", "What it reads"), ("by-hand", "Reading first")])
HTML = page("contribute", "Contribute", CSS, body, sub)
