"""Resume: the author's work, AI first (RL-RAG, open-weights models, agent infrastructure), then data platforms; the AI progression and the RL-RAG loop drawn. Internal systems of employers are described by what they do, never
by name."""
from page_shared import page

GH = "https://github.com/k8nstantin"

# the AI progression: year, step, one line; the last step is the accent
STEPS = [("1990–2009", "Oracle and ERP architecture", "Oracle Corporation, Texas Instruments, GE, Xerox: enterprise systems at scale"),
         ("2009–2018", "Databases at scale", "MySQL, PostgreSQL, Galera, Tungsten at Apple, Walmart, Telmate; 99.999% uptime at Ultimate Gaming"),
         ("2018–2025", "Data platforms", "Kafka CDC, Snowflake, Iceberg lakehouses; 6,000+ PostgreSQL databases to AlloyDB"),
         ("2025", "LLMs meet the database estate", "A knowledge network: LLM summaries of every object, vector search, MCP servers"),
         ("Apr–May 2026", "Graph retrieval and autonomous agents", "go-leiden written by agents, swindex graph index, SuperX trajectory capture"),
         ("Jul 2026", "The verifier becomes the reward", "A ground-truth verifier scores RAGs against the raw source; every gap is a reward"),
         ("Nov 2026 – now", "RL-RAG on open-weights models", "SchemaForge's proven rules; open-weights models RL-tuned against the verifier")]


def progression():
    rows, y0, step = [], 70, 66
    for i, (year, name, line) in enumerate(STEPS):
        cy, last = y0 + i * step, i == len(STEPS) - 1
        cls = "pri" if last else "box"
        rows.append(f'<circle cx="200" cy="{cy}" r="6" class="{cls}"/><line x1="206" y1="{cy}" x2="232" y2="{cy}" class="es"/>'
                    f'<rect x="232" y="{cy - 25}" width="784" height="50" rx="6" class="{cls}"/>'
                    f'<text x="24" y="{cy + 4}" class="m b6">{year}</text>'
                    f'<text x="248" y="{cy - 4}" class="b6">{name}</text><text x="248" y="{cy + 14}" class="lb">{line}</text>')
    h = y0 + (len(STEPS) - 1) * step + 40
    return (f'<svg class="d" viewBox="0 0 1040 {h}" role="img" aria-label="AI progression: from databases to RL-RAG, the ground truth becomes the reward">'
            f'<line x1="200" y1="{y0}" x2="200" y2="{y0 + (len(STEPS) - 1) * step}" class="ea"/>' + "".join(rows) + "</svg>")


# the RL-RAG loop: source, verifier, policy, score, update, back to the policy
LOOP = """<svg class="d" viewBox="0 0 1040 330" role="img" aria-label="The RL-RAG loop: the source is read whole into a ground-truth map; the policy answers; the verifier scores every answer fact by fact; the reward updates retriever, reranker and generator; the loop repeats.">
<defs><marker id="rl-a" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto"><path d="M0,0 L8,4 L0,8 z" class="mkf"/></marker></defs>
<rect x="20" y="40" width="220" height="74" rx="6" class="lg"/><text x="130" y="66" text-anchor="middle" class="m b6">raw sources</text><text x="130" y="84" text-anchor="middle" class="lb">catalogs, code, live servers</text><text x="130" y="99" text-anchor="middle" class="lb">read whole, never sampled</text>
<rect x="300" y="40" width="220" height="74" rx="6" class="file"/><text x="410" y="66" text-anchor="middle" class="m b6">ground-truth map</text><text x="410" y="84" text-anchor="middle" class="lb">every fact the source proves</text><text x="410" y="99" text-anchor="middle" class="lb">held-out questions per dimension</text>
<rect x="580" y="40" width="220" height="74" rx="6" class="eng"/><text x="690" y="66" text-anchor="middle" class="m b6">policy (the RAG)</text><text x="690" y="84" text-anchor="middle" class="lb">retriever, reranker, generator</text><text x="690" y="99" text-anchor="middle" class="lb">open-weights LLM + LoRA</text>
<rect x="580" y="214" width="220" height="74" rx="6" class="pri"/><text x="690" y="240" text-anchor="middle" class="m b6">verifier</text><text x="690" y="258" text-anchor="middle" class="lb">exact-gap scoring per fact</text><text x="690" y="273" text-anchor="middle" class="lb">fabrication penalised</text>
<rect x="300" y="214" width="220" height="74" rx="6" class="box"/><text x="410" y="240" text-anchor="middle" class="m b6">update</text><text x="410" y="258" text-anchor="middle" class="lb">GRPO with a KL anchor</text><text x="410" y="273" text-anchor="middle" class="lb">hard negatives from the gap log</text>
<rect x="840" y="127" width="180" height="74" rx="6" class="box"/><text x="930" y="153" text-anchor="middle" class="m b6">gap log</text><text x="930" y="171" text-anchor="middle" class="lb">each exact miss, kept</text><text x="930" y="186" text-anchor="middle" class="lb">the next round's work</text>
<line x1="240" y1="77" x2="298" y2="77" class="ea" marker-end="url(#rl-a)"/>
<line x1="520" y1="77" x2="578" y2="77" class="ea" marker-end="url(#rl-a)"/><text x="549" y="68" text-anchor="middle" class="lb m halo">asks</text>
<line x1="690" y1="114" x2="690" y2="212" class="ea" marker-end="url(#rl-a)"/><text x="698" y="167" class="lb m halo">answers</text>
<line x1="410" y1="114" x2="410" y2="150" class="es"/><path d="M410 150 H560 V251 H582" class="es" marker-end="url(#rl-a)"/><text x="486" y="143" text-anchor="middle" class="lb m halo">truth</text>
<line x1="580" y1="270" x2="522" y2="270" class="ea" marker-end="url(#rl-a)"/><text x="551" y="306" text-anchor="middle" class="lb m halo">reward</text>
<path d="M300 251 H262 V140 H560 V100 H578" class="ea" fill="none" marker-end="url(#rl-a)"/><text x="281" y="200" text-anchor="end" class="lb m halo">new weights</text>
<path d="M800 251 H930 V203" class="es" marker-end="url(#rl-a)"/>
</svg>"""

body = f"""
<header class="hero">
  <p class="eyebrow">Resume</p>
  <h1>Constantin Alexander</h1>
  <p>AI systems architect: RL-RAG, open-weights models, agent infrastructure, built on deep data-platform experience. I build
  retrieval systems trained by reinforcement against verifiable rewards: a ground-truth verifier scores every answer against the
  raw source, and every gap becomes training signal until the system knows the source exactly.</p>
  <div class="btns"><a class="btn btn-primary" href="https://www.linkedin.com/in/constantin-alexander/">LinkedIn</a>
  <a class="btn btn-secondary" href="{GH}">GitHub</a></div>
  <span class="note">English, Russian, Spanish, Georgian · organizer, the Silicon Valley MySQL Meetup · 30K+ LinkedIn followers</span>
</header>

<section id="focus"><p class="kicker">What I do</p><h2>Retrieval that has to be right, and proves it.</h2>
<div class="cards">
<div class="card"><h3>RL-RAG</h3><p>Verifiable rewards from a ground-truth verifier instead of human preference. It credits only facts the
source proves, so the one way to raise the reward is to know more, exactly. Built against the Goodhart trap of preference-tuned models.</p></div>
<div class="card"><h3>Open-weights models</h3><p>LoRA and QLoRA fine-tuning and RL post-training of open-weights LLMs on domain
knowledge, served privately next to the data, with the verifier deciding what ships.</p></div>
<div class="card"><h3>Knowledge as reward</h3><p>A knowledge network over a whole database estate, and SchemaForge, where every engine
rule is proven by a probe on a real server: exact, checkable truth an RL loop can score against.</p></div>
<div class="card"><h3>Agent infrastructure</h3><p>SuperX, an operating system for coding agents whose insert-only trajectory record
is ready-made RL data; go-leiden, a production library written end to end by autonomous agents.</p></div>
</div></section>

<section id="progression"><p class="kicker">AI progression</p><h2>From databases to RL-RAG: the ground truth becomes the reward.</h2>
<figure>{progression()}<figcaption>Each step built the exact ground truth the next one scores against: databases, then platforms, then
LLM retrieval over them, then a verifier that turns that truth into the reward for RL-RAG.</figcaption></figure></section>

<section id="rl-rag"><p class="kicker">How the RL-RAG works</p><h2>The verifier is the reward.</h2>
<p class="lede">A RAG is a policy: given a question it retrieves, reranks and generates. Preference tuning rewards the answer that
looks best; on deep, long-tail knowledge that drifts toward the plausible mean. Here the reward comes from outside the model, from
the source itself.</p>
<figure>{LOOP}<figcaption>The source is read whole into a ground-truth map; the policy answers held-out questions; the verifier scores
each answer fact by fact; the reward updates the retriever, reranker and generator; every miss is logged for the next round.</figcaption></figure>
<div class="cards two">
<div class="card"><h3>Ground truth</h3><p>Every source (catalog dumps, procedure code, live servers) is read whole into a map of the
facts it proves: objects, columns, what writes what, version behaviour. Never sampled, and never another extraction: judging a RAG
against a second extraction is a proxy checking a proxy.</p></div>
<div class="card"><h3>Reward</h3><p>Per question, the expected fact set from the map against the facts in the answer: recall of proven
facts, a penalty for any claim the source contradicts, nothing for phrasing or confidence. Rewards are verifiable, so the model
cannot raise its score by sounding right.</p></div>
<div class="card"><h3>Policy update</h3><p>GRPO over groups of sampled answers (advantage relative to the group, no learned value
model), a KL anchor to the reference model against drift, LoRA adapters on an open-weights base. The retriever and reranker train
on hard negatives taken from the gap log.</p></div>
<div class="card"><h3>Against reward hacking</h3><p>The verifier stays separate from the policy and is never trained with it. It never
fabricates a gap (when unsure it credits the RAG), never trusts a self-report, and re-reads the source on every check. Questions
rotate per dimension, so the policy cannot memorise the test.</p></div>
<div class="card"><h3>Serving</h3><p>Open-weights models quantised and served privately next to the data (vLLM, Ollama), so schemas
and code never leave the estate; frontier models measured on the same verifier for cost, privacy and exact accuracy side by side.</p></div>
<div class="card"><h3>Trajectories</h3><p>Agent runs are captured as insert-only trajectories (state, tool call, result, tokens), so
evaluation and RL datasets come from real work rather than synthetic prompts.</p></div>
</div></section>

<section id="experience"><p class="kicker">Experience</p><h2>Where it was built.</h2>
<h3>Gryphon AI <span class="small">Lead Data Architect, AI · current</span></h3>
<ul><li>Designed and built an RL-RAG knowledge network over the company's whole database estate: every table, view, procedure, event
and trigger summarized by an LLM with PII detection and index analysis, embedded for vector search, answered with source citations.</li>
<li>Built the ground-truth verifier whose gap log is the reward signal for the RAG and for open-weights model tuning.</li>
<li>Built a serverless Apache Iceberg lakehouse on GCP (BigLake, BigQuery, Dataproc Serverless, Apache Doris, Terraform), the ground
truth the models are scored against; MCP tools let agents ask for impact, drift and migration plans.</li></ul>
<h3>ProxySQL</h3><ul><li>MySQL and PostgreSQL connection pooling, query routing and caching at scale.</li></ul>
<h3>O'Reilly Auto Parts</h3><ul><li>GCP and Azure cloud migration: Snowflake, Kafka, Fivetran, Informatica; Apache Iceberg across
Snowflake and BigQuery; 6,000+ PostgreSQL databases to AlloyDB; Alation for GDPR and CCPA.</li></ul>
<h3>CareRev</h3><ul><li>Confluent Kafka as the unified pipeline; PostgreSQL CDC through Debezium to S3 and Snowflake; ksqlDB; Heroku
to AWS.</li></ul>
<h3>Everflow</h3><ul><li>Live-migrated Cloud SQL from MySQL 5.6 to 5.7 with zero downtime, where the vendor's path meant a
multi-day outage.</li></ul>
<h3>365 Retail Markets</h3><ul><li>On-premise to AWS: Snowflake, Kafka CDC, a streaming data lake, MySQL with ProxySQL, EMR and Spark.</li></ul>
<h3>Telmate <span class="small">Database Architect · 2016–2018</span></h3><ul><li>Highly available MySQL and MariaDB on PCI flash
and ZFS with ScaleArc; RDS to Aurora; Redshift; a Snowflake pilot.</li></ul>
<h3>Walmart eCommerce <span class="small">MySQL Galera Architect · 2015–2016</span></h3><ul><li>Galera architecture and deployment
at scale.</li></ul>
<h3>SpringbokSQL <span class="small">Founder · 2014–2016</span></h3><ul><li>MySQL and MariaDB appliances on FusionIO flash with
synchronous replication; a columnar analytics appliance; Postgres-XL.</li></ul>
<h3>Ultimate Gaming <span class="small">Database Architect · 2013–2014</span></h3><ul><li>99.999% uptime and no replication lag on
Virident flash with synchronous replication; reports from hours to minutes; Cassandra for messaging.</li></ul>
<h3>AccelerationDB <span class="small">Database Architect · 2009–2014</span></h3><ul><li>MySQL at scale for Zuora, Adchemy,
Constant Contact, HubSpot and others; organizer of the Silicon Valley MySQL Meetup.</li></ul>
<h3>Akiban, Apple, Continuent <span class="small">2009–2011</span></h3><ul><li>Lead Database Architect at Akiban (group index,
first customer); MySQL architect for Apple's iAd; Tungsten replication architect at Continuent.</li></ul>
<h3>Earlier <span class="small">1990–2009</span></h3><ul><li>Oracle Corporation (managing principal consultant), Texas Instruments,
GE, Xerox Global Services, 24 Hour Fitness, Audio Audit (Oracle to MySQL, $3M saved): ERP and Oracle architecture, teams of up to six.</li></ul>
</section>

<section id="projects"><p class="kicker">Open source</p><h2>Projects.</h2>
<div class="scroll"><table class="t"><thead><tr><th>Project</th><th>What it is</th><th>Stack</th></tr></thead><tbody>
<tr><td><a href="{GH}/schema-forge">SchemaForge</a></td><td>RL-RAG ground truth for database change: MySQL 5.7 to 9.7 read live, every engine rule proven on a real server, served to people and agents</td><td>Rust, PostgreSQL</td></tr>
<tr><td><a href="{GH}/superx">SuperX</a></td><td>Operating system for coding agents: every trajectory captured into an insert-only graph, the work scheduled and dispatched</td><td>Rust, SurrealDB</td></tr>
<tr><td><a href="{GH}/swindex">swindex</a></td><td>Graph retrieval for RAG: Leiden communities and hub routing answer multi-hop questions in microseconds</td><td>Rust, Fjall</td></tr>
<tr><td><a href="{GH}/go-leiden">go-leiden</a></td><td>First native Go Leiden (the algorithm behind GraphRAG), written end to end by autonomous agents</td><td>Go</td></tr>
<tr><td><a href="{GH}/kungfu">KungFu</a></td><td>Branchless version control for agents: CRDT merges, signed mutations, an MCP server</td><td>Rust, Loro</td></tr>
<tr><td><a href="{GH}/eventhorizon">EventHorizon</a></td><td>Semantic gateway between agents and data sources: MCP, REST, gRPC, DataFusion federation, Cedar</td><td>Rust</td></tr>
<tr><td><a href="{GH}/mcps">mcps</a></td><td>MCP servers that give agents typed access to real databases</td><td>MCP</td></tr>
</tbody></table></div></section>

<section id="skills"><p class="kicker">Skills</p><h2>The stack.</h2>
<div class="scroll"><table class="t"><tbody>
<tr><td><b>RL-RAG</b></td><td>Verifiable rewards from ground truth; reward design against Goodhart and over-optimization; GRPO, PPO, DPO; gap logs as training signal for retrievers, rerankers and generators; agent trajectories as RL data</td></tr>
<tr><td><b>Open-weights models</b></td><td>Llama, Qwen, Mistral, Gemma; LoRA and QLoRA; RL post-training; quantization; vLLM, Ollama, Vertex AI; open-weights against frontier on cost, privacy and accuracy</td></tr>
<tr><td><b>Retrieval</b></td><td>LLM summarization with PII detection; embeddings and vector search; graph retrieval (Leiden, hub-routed multi-hop); source-cited answers</td></tr>
<tr><td><b>Agents</b></td><td>MCP server design; orchestration over dependency graphs; telemetry from agent transcripts; autonomous coding agents shipping production code</td></tr>
<tr><td><b>Systems</b></td><td>Rust, Go, SQL, Python; insert-only and SCD-2 substrates; CRDTs; DataFusion; Cedar</td></tr>
<tr><td><b>Data</b></td><td>Iceberg lakehouses on GCP; Snowflake; Kafka and Debezium CDC; MySQL, MariaDB, PostgreSQL and Oracle at scale; 99.999% HA; zero-downtime migrations; Terraform</td></tr>
</tbody></table></div>
<p class="small">City University of Seattle, Bachelor's, Accounting · Six Sigma Green Belt · Oracle Consulting Bootcamp</p></section>
"""

CSS = """
section ul{margin:4px 0 0;padding-left:20px;color:var(--ink2)}section li{margin:3px 0;max-width:86ch}
"""
HTML = page("resume", "Constantin Alexander · Resume", CSS, body,
            sub='<a href="#focus">What I do</a> <a href="#progression">AI progression</a> <a href="#rl-rag">How the RL-RAG works</a> '
                '<a href="#experience">Experience</a> <a href="#projects">Projects</a> <a href="#skills">Skills</a>')
