// The first cut's top bar (docs/prototypes/ui_first_cut_screens_v2.html, .topbar): the SF mark (back to Schemas),
// where you are as crumbs, what sits beside them (a schema's engine and its last read), then the screen's own actions
// on the right.
import { ReactNode } from "react";

export type Crumb = { label: ReactNode; href?: string };

export function Topbar({ crumbs, beside, children }: { crumbs: Crumb[]; beside?: ReactNode; children?: ReactNode }) {
  return (
    <div className="topbar">
      <a className="brand-lockup" href="#/"><span className="brand-mark">SF</span>SchemaForge</a>
      <div className="crumbs">
        {crumbs.map((c, i) => (
          <span key={i}>
            {i > 0 && <span className="sep">▸</span>}
            {c.href ? <a href={c.href}>{c.label}</a> : <span className="here">{c.label}</span>}
          </span>
        ))}
      </div>
      {beside}
      <div className="spacer" />
      {children}
    </div>
  );
}
