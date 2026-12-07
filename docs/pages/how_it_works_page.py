"""How it works: the product as a machine, one animated drawing (docs/pages/how_it_works_machine.html): the harvester and
Sonar gear trains, the one store, the rules gearbox, and the answers for the person and the agent."""
import os
from page_shared import e, links, page

L = links()
MACHINE = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "how_it_works_machine.html"), encoding="utf-8").read()

body = f"""
<header class="hero">
  <p class="eyebrow">How it works</p>
  <h1>The machine: raw servers in, proven answers out.</h1>
  <p>Two gear trains do the gathering. The harvester learns each MySQL release from its own server; Sonar reads your database
  exactly as it is. Everything lands as rows in one store, and the rules gearbox meshes the two to answer: what does this change,
  this version, this server do to my schema?</p>
  <div class="btns"><a class="btn btn-primary" href="{e(L.get("site", "#"))}">Back to the front page</a>
  <a class="btn btn-secondary" href="{e(L.get("database", "#"))}">The database</a></div>
</header>
<section id="machine" class="machine">{MACHINE}</section>
"""

CSS = """
.machine .frame{overflow-x:auto;border-radius:18px;background:radial-gradient(ellipse at 55% 45%,#2B0B3B,#14031C 75%);border:1px solid #3E1752}
.machine svg.m{display:block;width:100%;min-width:1100px;height:auto}
.machine svg.m text{font-family:var(--sans);fill:#F4EAFA}
.machine .t1{font:700 26px var(--head)}.machine .t2{font:600 17px var(--sans)}.machine .t3{font:400 15px var(--sans);fill:#CDB6DB}
.machine .mono{font:500 14px var(--mono)}
.machine .spin{transform-box:fill-box;transform-origin:center;animation:sfspin var(--d,8s) linear infinite}
.machine .ccw{animation-direction:reverse}
.machine .beltmove{animation:sfbelt 9s linear infinite}
.machine .blink{animation:sfblink 1.2s steps(2) infinite}
@keyframes sfspin{to{transform:rotate(360deg)}}
@keyframes sfbelt{to{transform:translateX(420px)}}
@keyframes sfblink{50%{opacity:0}}
@media (prefers-reduced-motion:reduce){.machine .spin,.machine .beltmove,.machine .blink{animation:none}.machine .tok{display:none}}
.machine .legend{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,15em),1fr));gap:12px;margin-top:18px}
.machine .legend div{border-left:4px solid;padding:4px 12px}
.machine .legend b{display:block;font:700 17px var(--head)}.machine .legend span{color:var(--ink2);font-size:14.5px}
"""
HTML = page("how", "How %PRODUCT% works", CSS, body)
