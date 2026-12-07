"""The site's front page: the mission, what it does, every database a plugin, how it works, and how to join."""
import page_shared
from page_shared import REPO, Svg, e, links, page
from doc_pages import doc_href

L = links()


def shot(name, alt):
    """A screenshot of the prototype, a file of the site."""
    return f'<img class="shot" src="screenshots/{name}" alt="{e(alt)}" loading="lazy">'


def card(title, text):
    return f'<div class="card"><h3>{title}</h3><p>{text}</p></div>'


g = Svg(1040, 260, "Your database is read into one PostgreSQL, where the model, its history and what is worked out about it can be asked together.")
g.box("src", 30, 100, 210, 60, "your database", "a dump, DDL or the live server", cls="box")
g.box("agent", 30, 190, 210, 52, "your coding agent", "designs and asks, over MCP", cls="box")
g.band(330, 20, 690, 230, "one PostgreSQL 18, bundled")
for k, x, title, sub in [("m", 360, "the model", "every object, column, key, rule"), ("l", 580, "its history", "every change, undoable"),
                         ("i", 800, "what is worked out", "dependencies, findings, meaning")]:
    g.box(k, x, 80, 200, 60, title, sub, cls="lg" if k == "l" else ("eng" if k == "i" else "pri"))
g.arrow("src", "m", "read", cls="ea")
g.parts.append('<line x1="242" y1="216" x2="560" y2="216" class="ea" marker-end="url(#mka)"/>')
g.text(560, 236, "one SQL query, all three at once", "lb m", "middle")
g.containers = set()
flow_svg = g.render()

does = "".join(card(a, b) for a, b in [
    ("An agent and an architect on one live model", "Your coding agent changes the schema through MCP, one checked operation at a time, and every change lands on the canvas at once. Its changes for one prompt form a turn you accept or reject whole."),
    ("Rules, designed ahead and enforced", "\"Every table has a primary key\", \"money is decimal, never float\": linked before design starts, checked on every change. A hard rule refuses a break; a soft one shows it."),
    ("The agent designs rules too", "It reads a schema and proposes rules with its evidence; each is verified, then approved by the architect, and enforced from then on."),
    ("Compatible across databases", "Across every engine: every type that would be lost, widened or approximated in a move between them is named, with the reason."),
    ("CDC as a goal", "Say what a schema has to do (\"feed it by CDC\", \"land PostgreSQL in Iceberg\") and see the gap: keys Debezium can follow, identifier fields, merge-on-read."),
    ("Starts from what exists", "It reads dumps, hand-written DDL and live databases, works out what depends on what and what is wrong, and keeps exactly as written whatever it does not model."),
])
plugins = "".join(card(a, b) for a, b in [
    ("engine_mysql: built", "Every object of MySQL 5.7, 8.0, 8.4 and 9.7 read from a live server, stored, and written back identical; with its family: Percona Server, Amazon RDS, Cloud SQL and Amazon Aurora, and TiDB by the same rule."),
    ("engine_postgresql: next", "PostgreSQL 15 to 18, its own and far larger design on the same principles; with its family: Amazon RDS, Cloud SQL, Amazon Aurora, AlloyDB, Spanner and CockroachDB."),
    ("Two engines, a dozen databases", "A managed service or compatible database is a subset of its family's engine: what it refuses is a declared fact, what it adds a typed table or a declared option. Never a new engine."),
])
SQL = """-- a sketch of the planned insight layer: tables about billing that refer to customers
SELECT o.name, d.kind, d.from_object AS used_by
FROM   cortex.objects o
JOIN   insight.embeddings  v ON v.subject = o.id
LEFT JOIN insight.dependencies d ON d.to_object = o.id      -- what reads or writes it
WHERE  EXISTS (SELECT 1 FROM cortex.relationships r
               WHERE r.from_object = o.id AND r.to_object = 'o_customers')
ORDER  BY v.vector <=> embedding('tables about billing')   -- pgvector: by meaning
LIMIT  10;"""

body = f"""
<header class="hero">
  <p class="eyebrow">Open source · MySQL, PostgreSQL, Iceberg · MCP</p>
  <h1>You design the structure. Your agents build on it.</h1>
  <p class="claim">Change anything. Break nothing. You and your agents, together.</p>
  <p class="big">Everyone is wrapping AI in another harness. Agents need something stronger: a structure. A database schema is the most exact spec an agent can be given: every table, column, key and type stated once, and held by the database itself.</p>
  <p>%PRODUCT% is where you design that structure and keep control of it: the source your data comes from, the destination it lands in (an analytics store, a lakehouse, the schema behind your app), on each engine, with that engine's full knowledge, release by release, inside the design. Your coding agent works on the same design through MCP; you see every change it makes, and you decide what lands.</p>
  <div class="btns"><a class="btn btn-primary" href="{e(L.get("how", "#"))}">How it works</a>
  <a class="btn btn-secondary" href="%REPO%">GitHub</a>
  <a class="btn btn-secondary" href="{e(L.get("contribute", "#"))}">Build it with us</a></div>
  <span class="note">Being built in the open, every database a plugin.</span>
</header>

<section id="see" class="screen-hero"><figure class="screen">{shot("neighbourhood-graph.jpg", "A table at the centre of its neighbourhood: the tables its keys link, the views and routines that read it, a schema outside it, and its partitions")}<figcaption>The structure, seen whole: <code>orders</code> at the centre, the keys that link it, the view and the procedure that read its columns (with the SQL that proves it), a schema outside it, and how its partitions split the data.</figcaption></figure></section>

<section id="why"><p class="kicker">Why %PRODUCT%</p><h2>The structure holds what no harness can.</h2>
<div class="cards two">
<div class="card big"><h3>Every engine's knowledge, inside the database</h3><p>What each release of an engine accepts, refuses and defaults to, read from the real server and proven there, stored as rows beside your design. MySQL first: 5.7, 8.0, 8.4 and 9.7 and Percona Server, every object read, stored and written back identical. A design is checked against the release it runs on, not against a manual.</p><a class="go" href="{e(L.get("engines", "#"))}">The engines →</a></div>
<div class="card big"><h3>Source and destination, designed as one</h3><p>Design the schema your data starts in and the one it ends up in, on different engines if you like: MySQL feeding a lakehouse, PostgreSQL behind your app. Both are structures your agents build between; being built next, a change to one shows what it breaks in the other, before it lands (<a href="doc-change-across-systems.html">the design</a>).</p><a class="go" href="#ways">Ways to work →</a></div>
<div class="card big"><h3>Kept exactly as you designed it</h3><p>Every change your agent makes is recorded and can be undone, and its changes for one prompt form a turn you accept or reject whole. The database itself refuses a change that breaks the design's rules. Nothing lands that you did not see.</p><a class="go" href="{e(L.get("database", "#"))}">The database →</a></div>
</div>
<div class="cards two">
<div class="card big"><h3>Convert from one engine to another</h3><p>Every engine maps its database once into one shared model and Apache Arrow's types. So a schema moves from MySQL to PostgreSQL, from PostgreSQL to Iceberg, or back, as one step through the hub, never a converter per pair. Every move names each type kept, widened, approximated or lost, and a new engine converts to all the others the day it arrives.</p><a class="go" href="{e(L.get("engines", "#"))}#families">The engines and their families →</a></div>
<div class="card big"><h3>The schema's intelligence, stored with it</h3><p>What depends on what, what each object means, what breaks your rules: worked out from the schema and kept beside it in the same PostgreSQL, with the embeddings to find it by meaning. You and your agent ask in plain words, and one SQL query searches by meaning, structure and lineage at once.</p><a class="go" href="#one-place">How it is stored →</a></div>
</div></section>

<section id="ways"><p class="kicker">Work any way you like</p><h2>Design from scratch, start from what exists, or let your agent lead.</h2>
<div class="cards">
<div class="card"><h3>From scratch</h3><p>Start a new schema for the engine you choose and design it on the canvas, every change checked against your rules as you make it.</p></div>
<div class="card"><h3>Reverse-engineer what exists</h3><p>Read in a database (a dump, its DDL or the live server) and get its whole design back, with what depends on what and what is wrong with it.</p></div>
<div class="card"><h3>Prompt your agent, together</h3><p>Ask your coding agent for a design and work on it side by side: it changes the schema through MCP while you edit, point at things and steer.</p></div>
<div class="card"><h3>Let the agent design, you watch</h3><p>Hand the agent the job and watch every change land on the canvas, then accept or reject its turn whole.</p></div>
<div class="card"><h3>All of the above</h3><p>On one schema, at any time: start from an existing database, convert it to another engine, redesign it with your agent, and keep everything it learned about the schema.</p></div>
</div></section>

<section id="does"><p class="kicker">What it does</p><h2>Design, check and manage the schema, with your agent.</h2>
<div class="cards two">{does}</div>
<figure class="screen">{shot("table-and-turn.jpg", "The prototype's canvas: a table the agent designed, its turn waiting for a verdict")}<figcaption>The prototype, which proved the loop: the agent's design on the canvas, its turn waiting to be accepted or rejected. The product is being rebuilt on the design this site describes; the prototype stays as the <code>prototype</code> tag.</figcaption></figure></section>

<section id="plugins"><p class="kicker">Every database a plugin</p><h2>Choose a database first; everything follows it.</h2>
<p class="lede">The canvas, the MCP, the rules and the store know no database. Each database is an engine plugin: its own namespace of typed tables in the one database, its own owner and its own service account, the only writer of its tables, plugged into the cortex every engine shares. <a href="{e(L.get("engines", "#"))}">The engines, their families and how they plug in →</a></p>
<div class="cards">{plugins}</div></section>

<section id="one-place"><p class="kicker">How it works</p><h2>One PostgreSQL holds the design, its history and what is worked out about it.</h2>
<figure>{flow_svg}<figcaption>Every change is recorded and can be undone; the database itself refuses any change that breaks a rule.</figcaption></figure>
<pre class="sql">{e(SQL)}</pre>
<div class="cards">
{card("Your data stays yours", "Meaning is found with embeddings from a model you choose: one that runs on your machine, so nothing leaves it, or an embedding API you pick, per workspace. Reading a live database sends only statements that read; no password is ever stored.")}
{card("Why PostgreSQL, not SQLite", "The database itself enforces every rule, the search index sits beside the design, and the same code serves a team server. The cost: a larger download, a small private server per open workspace, and upgrades the app handles for you.")}
{card("Next to the tools you know", "Atlas, Bytebase and Flyway plan and apply migrations; dbdiagram and drawDB draw diagrams; Prisma defines a schema in application code. %PRODUCT% is for designing and managing the schema itself, with your own agent, under rules the database enforces. <a href='" + doc_href("market") + "'>More</a>")}
</div></section>

<section id="contribute"><div class="cta"><p class="kicker">A collaborative learning exercise</p><h2>Learn data products, agent coding and spec-driven development, by building one together.</h2>
<p class="lede">%PRODUCT% is built in the open, the way it asks you to work: each piece of work is written down first as a task; one agent builds it; tests and a person's review decide; every lesson improves the method. Point your agent at the project and it will show you what is open now. Anyone can take up the same task, and the best build is merged.</p>
<div class="btns"><a class="btn btn-primary" href="{e(L.get("contribute", "#"))}">Contribute with your agent</a>
<a class="btn btn-outline" href="{e(L.get("home", "#"))}">Read the design</a></div></div></section>
"""
CSS = """.hero p.claim{font-size:28px;line-height:1.25;font-weight:700;color:#E9A8FF;margin:-6px 0 22px}
@media (max-width:640px){.hero p.claim{font-size:22px}}
.hero p.big{font-size:21px;color:var(--ink);font-weight:500}
.screen-hero{padding-top:0}.screen-hero .shot{box-shadow:0 18px 48px rgba(0,0,0,.45)}
.card.big{padding:22px 22px 18px}.card.big h3{font-size:22px;margin-bottom:8px}.card.big p{font-size:15.5px}.card .go{display:block;margin-top:12px;font:600 13px var(--mono)}
.shot{display:block;width:100%;height:auto;border-radius:10px;border:1px solid var(--line)}
figure.screen svg{min-width:0}
.sql{font:13px/1.6 var(--mono);background:var(--surface);border:1px solid var(--line);border-radius:12px;padding:16px 18px;color:var(--ink);overflow-x:auto;margin:14px 0 0}"""
sub = " ".join(f'<a href="#{k}">{v}</a>' for k, v in [("why", "Why"), ("ways", "Ways to work"), ("does", "What it does"), ("plugins", "Every database a plugin"), ("one-place", "How it works"), ("contribute", "Contribute")])
HTML = page("site", "%PRODUCT%", CSS, body, sub)
