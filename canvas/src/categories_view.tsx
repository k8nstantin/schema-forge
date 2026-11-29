// Categories: what belongs together (docs/canvas_perspectives.xml). Namespaces, then their families as cards listing
// their tables and the families they link to. A card off screen is not laid out (content-visibility), so a design of
// hundreds of families opens at once.
import type { Context } from "./canvas_context.ts";
import { familyKey } from "./canvas_context.ts";

export function CategoriesView({ ctx }: { ctx: Context }) {
  const namespaces = [...ctx.ix.view.namespaces].sort((a, b) => a.position - b.position);
  // where each family links to, by count
  const linksOut = new Map<string, Map<string, number>>();
  for (const l of ctx.shape.links) {
    const from = ctx.familyOf.get(l.from);
    const to = ctx.familyOf.get(l.to);
    if (!from || !to || familyKey(from) === familyKey(to)) continue;
    const counts = linksOut.get(familyKey(from)) ?? new Map<string, number>();
    counts.set(familyKey(to), (counts.get(familyKey(to)) ?? 0) + 1);
    linksOut.set(familyKey(from), counts);
  }
  return (
    <section className="perspective categories">
      {namespaces.map((ns) => {
        const families = ctx.shape.families.filter((f) => f.namespace === ns.id);
        if (families.length === 0) return null;
        return (
          <div key={ns.id} className="category-namespace">
            <h2>
              {ns.name} <span className="muted">· {families.length} families</span>
            </h2>
            <div className="family-cards">
              {families.map((f) => {
                const key = familyKey(f);
                const out = [...(linksOut.get(key) ?? new Map<string, number>())].sort((a, b) => b[1] - a[1]);
                return (
                  <article key={key} className={`family-card tint-${ctx.tint(f.objects[0] ?? "") % 6}`} data-family={f.name}>
                    <header>
                      <button type="button" className="link-button" onClick={() => ctx.navigate("map", key)}>
                        {f.name}
                      </button>
                      <span className="muted">
                        {f.objects.length} tables{f.source === "area" ? " · area" : ""}
                      </span>
                    </header>
                    <ul>
                      {f.objects.slice(0, 12).map((id) => (
                        <li key={id}>
                          <button
                            type="button"
                            className="link-button"
                            onPointerEnter={() => ctx.point(id)}
                            onClick={() => ctx.navigate("table", id)}
                          >
                            {ctx.ix.objects.get(id)?.name}
                          </button>
                        </li>
                      ))}
                      {f.objects.length > 12 ? <li className="muted">and {f.objects.length - 12} more</li> : null}
                    </ul>
                    {out.length ? (
                      <footer className="muted">
                        links to {out.slice(0, 4).map(([k, n]) => `${ctx.families.get(k)?.name ?? k} (${n})`).join(", ")}
                        {out.length > 4 ? ` and ${out.length - 4} more` : ""}
                      </footer>
                    ) : null}
                  </article>
                );
              })}
            </div>
          </div>
        );
      })}
      {ctx.shape.shared_keys.length ? (
        <p className="muted shared">
          Shared keys, referred to too widely to draw:{" "}
          {ctx.shape.shared_keys.map((s) => `${ctx.ix.objects.get(s.object)?.name} (${s.referred_by})`).join(", ")}
        </p>
      ) : null}
    </section>
  );
}
