// The first cut's meshed gear train (docs/prototypes/ui_first_cut_screens_v2.html, screen 08, renderMeshedGears):
// one gear a step, 14 teeth on a pitch radius of 44, each pair of neighbours exactly 88 apart so their teeth mesh,
// turning in turn. A step done is drawn in the engine's colour, the one running in the accent's and glowing, the
// ones to come plain. A step that failed is drawn broken, its teeth stripped, in the critical colour (the owner's
// standard for processing).

const R = 44;
const TEETH = 14;
const DX = 78;
const DY = Math.sqrt((2 * R) ** 2 - DX ** 2);
const START_X = 220;

/** The design's tooth outline; `stripped` teeth are left out, their place a bare root. */
function gearPath(teeth: number, rPitch: number, depth: number, stripped: Set<number>): string {
  const rOuter = rPitch + depth * 0.55;
  const rRoot = rPitch - depth * 0.55;
  const step = (Math.PI * 2) / teeth;
  let d = "";
  for (let i = 0; i < teeth; i++) {
    const a0 = i * step;
    const angles = stripped.has(i)
      ? [[a0, rRoot], [a0 + step * 0.5, rRoot], [a0 + step * 0.82, rRoot]]
      : [[a0, rRoot], [a0 + step * 0.18, rRoot], [a0 + step * 0.32, rOuter], [a0 + step * 0.68, rOuter], [a0 + step * 0.82, rRoot]];
    angles.forEach(([a, r], idx) => {
      d += `${i === 0 && idx === 0 ? "M" : "L"}${(Math.cos(a) * r).toFixed(2)},${(Math.sin(a) * r).toFixed(2)} `;
    });
  }
  return d + "Z";
}

const WHOLE = gearPath(TEETH, R, 10, new Set());
const BROKEN = gearPath(TEETH, R, 10, new Set([1, 2, 5, 6, 7, 10, 12]));

export type Gear = { label: string; sub: string; state: "done" | "running" | "pending" | "failed" };

export function GearTrain({ gears, angle }: { gears: Gear[]; angle: number }) {
  const coords = gears.map((_, k) => [START_X + k * DX, k % 2 === 0 ? 82 : 82 + DY]);
  return (
    <svg viewBox="0 0 760 220" style={{ width: "100%", maxWidth: 740, height: 210 }} role="img" aria-label="the read's steps as a gear train">
      <defs>
        <filter id="gearGlow" x="-20%" y="-20%" width="140%" height="140%">
          <feDropShadow dx="0" dy="0" stdDeviation="5" floodColor="var(--accent)" floodOpacity="0.55" />
        </filter>
      </defs>
      <polyline points={coords.map((c) => c.join(",")).join(" ")} fill="none" stroke="var(--border-strong)" strokeWidth="6" strokeLinecap="round" />
      {gears.map((g, k) => {
        const [cx, cy] = coords[k];
        const dir = k % 2 === 0 ? 1 : -1;
        const phase = k % 2 === 1 ? 180 / TEETH : 0;
        // a broken gear stops where it broke; the others turn while the read runs
        const rot = (g.state === "failed" ? 0 : dir * angle) + phase;
        const stroke = g.state === "failed" ? "var(--crit)" : g.state === "running" ? "var(--accent)" : g.state === "done" ? "var(--engine)" : "var(--border-strong)";
        const fill = g.state === "failed" ? "var(--crit-soft)" : g.state === "running" ? "var(--accent-soft)" : g.state === "done" ? "var(--engine-soft)" : "var(--raised)";
        return (
          <g key={k} transform={`translate(${cx},${cy})`} filter={g.state === "running" ? "url(#gearGlow)" : undefined}>
            <g transform={`rotate(${rot.toFixed(1)})`}>
              <path d={g.state === "failed" ? BROKEN : WHOLE} fill={fill} stroke={stroke} strokeWidth={g.state === "running" || g.state === "failed" ? 2.4 : 1.5} />
              <circle r="16" fill="var(--surface)" stroke={stroke} strokeWidth="2" />
              <circle r="5" fill={stroke} />
            </g>
            <text y={k % 2 === 0 ? -56 : 70} textAnchor="middle" fill="var(--ink)" fontSize="12" fontWeight="700">{g.label}</text>
            <text y={k % 2 === 0 ? -41 : 85} textAnchor="middle" fill={g.state === "failed" ? "var(--crit)" : "var(--muted)"} fontSize="11" fontFamily="JetBrains Mono, monospace">{g.sub}</text>
          </g>
        );
      })}
    </svg>
  );
}
