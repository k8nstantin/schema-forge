// The read screen (task SF-88, step 7; decision read-screen; docs/prototypes/read-screen.html): the gear train drawn on
// a canvas element as the prototype draws it, one gear per step the engine declares, the current one lit, the done ones
// marked, a skipped one faded with why; beside it, what is gathered now, its why, the last statement sent, what came
// back; under it, step n of m, statements sent, the engine's limits, the time taken; the steps listed below, each state
// said in words as well as shown. Reduced motion is honoured: the train is drawn still. Stored: Open the design;
// failed: where and why, and Read again. It follows the bell's Read rings and reads the whole view again whenever a
// step ends and every two seconds while it runs, so a page that misses rings loses nothing.
import { useEffect, useRef, useState } from "react";

import { goTo } from "./app_pages.ts";
import type { Client, ReadStep, ReadView } from "./server_client.ts";

/** Tooth size: a gear of radius r has 2r / MOD teeth, so neighbours mesh. */
const MOD = 9;
/** Radii and the angle each gear sits at from the one before, as the prototype lays them, repeated for more steps. */
const PLAN = [64, 40, 76, 46, 58, 88, 42, 70];
const ANG = [0.15, -0.55, 0.35, -0.4, 0.5, -0.3, 0.45, 0];
const WIDTH = 1280;
const HEIGHT = 800;

interface Gear {
  x: number;
  y: number;
  r: number;
  teeth: number;
  ratio: number;
  phase: number;
}

/** One gear per step, each meshing with the one before, fitted to the canvas. */
function layout(count: number): Gear[] {
  const gears: Gear[] = [];
  let prev: Gear | null = null;
  for (let i = 0; i < count; i++) {
    const r0 = PLAN[i % PLAN.length] ?? 60;
    const teeth = Math.max(8, Math.round((2 * r0) / MOD));
    const r = (teeth * MOD) / 2;
    let x = 150;
    let y = 420;
    let ratio = 1;
    let phase = 0;
    if (prev) {
      const d = prev.r + r + 2;
      const a = ANG[i % ANG.length] ?? 0;
      x = prev.x + d * Math.cos(a);
      y = prev.y + d * Math.sin(a);
      ratio = (-prev.ratio * prev.r) / r;
      phase = Math.PI / teeth;
    }
    const g = { x, y, r, teeth, ratio, phase };
    gears.push(g);
    prev = g;
  }
  if (gears.length === 0) return gears;
  const minX = Math.min(...gears.map((g) => g.x - g.r));
  const maxX = Math.max(...gears.map((g) => g.x + g.r));
  const minY = Math.min(...gears.map((g) => g.y - g.r));
  const maxY = Math.max(...gears.map((g) => g.y + g.r));
  const s = Math.min(1180 / (maxX - minX), 640 / (maxY - minY), 1.6);
  return gears.map((g) => ({
    ...g,
    x: 50 + (g.x - minX) * s + (1180 - (maxX - minX) * s) / 2,
    y: 60 + (g.y - minY) * s + (680 - (maxY - minY) * s) / 2,
    r: g.r * s,
  }));
}

function gearPath(c: CanvasRenderingContext2D, g: Gear, a: number) {
  const tip = g.r + MOD * 0.55;
  const root = g.r - MOD * 0.7;
  const n = g.teeth;
  c.beginPath();
  for (let i = 0; i < n; i++) {
    const t = a + (i * 2 * Math.PI) / n;
    const w = Math.PI / n;
    const pts: [number, number][] = [
      [root, t - w * 0.62],
      [tip, t - w * 0.32],
      [tip, t + w * 0.32],
      [root, t + w * 0.62],
    ];
    pts.forEach(([rad, ang], k) => {
      const px = g.x + rad * Math.cos(ang);
      const py = g.y + rad * Math.sin(ang);
      if (i === 0 && k === 0) c.moveTo(px, py);
      else c.lineTo(px, py);
    });
    const nx = t + w * 1.38;
    c.lineTo(g.x + root * Math.cos(nx), g.y + root * Math.sin(nx));
  }
  c.closePath();
}

function css(v: string): string {
  return getComputedStyle(document.documentElement).getPropertyValue(v).trim();
}

/** Draws the train at an angle, each gear as its step's state. */
function drawTrain(c: CanvasRenderingContext2D, gears: Gear[], steps: ReadStep[], angle: number) {
  const C = { steel: css("--line"), dark: css("--muted"), accent: css("--accent"), done: css("--done"), fail: css("--fail"), surf: css("--panel"), ink: css("--text"), muted: css("--muted") };
  c.clearRect(0, 0, WIDTH, HEIGHT);
  gears.forEach((g, i) => {
    const st = steps[i];
    const state = st?.state ?? "waiting";
    const a = angle * g.ratio + g.phase;
    const fill = state === "running" ? C.accent : state === "done" ? C.done : state === "failed" ? C.fail : C.steel;
    c.save();
    if (state === "running") {
      c.shadowColor = C.accent;
      c.shadowBlur = 28;
    }
    gearPath(c, g, a);
    c.fillStyle = fill;
    c.globalAlpha = state === "skipped" ? 0.35 : 1;
    c.fill();
    c.restore();
    c.globalAlpha = state === "skipped" ? 0.35 : 1;
    // the hub and spokes
    c.beginPath();
    c.arc(g.x, g.y, g.r * 0.62, 0, 7);
    c.fillStyle = C.surf;
    c.fill();
    c.strokeStyle = state === "waiting" || state === "skipped" ? C.dark : fill;
    c.lineWidth = 3;
    for (let k = 0; k < 4; k++) {
      const s = a + (k * Math.PI) / 2;
      c.beginPath();
      c.moveTo(g.x + g.r * 0.18 * Math.cos(s), g.y + g.r * 0.18 * Math.sin(s));
      c.lineTo(g.x + g.r * 0.6 * Math.cos(s), g.y + g.r * 0.6 * Math.sin(s));
      c.stroke();
    }
    c.beginPath();
    c.arc(g.x, g.y, g.r * 0.62, 0, 7);
    c.stroke();
    // its number, its name, and its state in a word: never colour alone
    c.globalAlpha = 1;
    c.fillStyle = state === "skipped" ? C.muted : C.ink;
    c.textAlign = "center";
    c.font = `600 ${Math.max(15, g.r * 0.2)}px ui-monospace, monospace`;
    c.fillText(String(i + 1), g.x, g.y - g.r * 0.24);
    c.font = `600 ${Math.max(13, Math.min(19, g.r * 0.16))}px system-ui, sans-serif`;
    const words = (st?.name ?? "").split(" ");
    const lines = words.length > 2 ? [words.slice(0, 2).join(" "), words.slice(2).join(" ")] : [st?.name ?? ""];
    lines.forEach((ln, k) => c.fillText(ln, g.x, g.y + g.r * 0.05 + k * Math.max(15, g.r * 0.18)));
    c.font = `500 ${Math.max(11, g.r * 0.12)}px ui-monospace, monospace`;
    c.fillStyle = C.muted;
    c.fillText(state, g.x, g.y + g.r * 0.05 + lines.length * Math.max(15, g.r * 0.18));
  });
}

/** A time in seconds, as the read screen shows it. */
function seconds(ms: number): string {
  return `${(ms / 1000).toFixed(1)} s`;
}

export function ReadScreen({ client, read }: { client: Client; read: string }) {
  const [view, setView] = useState<ReadView | null>(null);
  const [error, setError] = useState<string | null>(null);
  const canvas = useRef<HTMLCanvasElement | null>(null);
  const latest = useRef<ReadView | null>(null);
  // the train's angle outlives a redraw, so a ring never turns it back
  const angle = useRef(0);

  // the read as the server holds it: at once, whenever a step ends, and every two seconds while it runs
  useEffect(() => {
    let stopped = false;
    const refresh = () => {
      client
        .read(read)
        .then((v) => {
          if (stopped) return;
          latest.current = v;
          setView(v);
          setError(null);
        })
        .catch((e: unknown) => {
          if (!stopped) setError(String(e));
        });
    };
    refresh();
    const timer = window.setInterval(() => {
      if (latest.current?.outcome !== "stored" && latest.current?.outcome !== "failed") refresh();
    }, 2000);
    const stop = client.bell(
      (ring) => {
        if (ring.ring !== "read" || ring.read !== read) return;
        const current = latest.current;
        if (current) {
          const steps = current.steps.map((s) => (s.id === ring.step ? ring.state : s));
          const next = { ...current, steps, sent: steps.reduce((n, s) => n + s.statements, 0) };
          latest.current = next;
          setView(next);
        }
        if (ring.state.state !== "running") refresh();
      },
      refresh,
    );
    return () => {
      stopped = true;
      window.clearInterval(timer);
      stop();
    };
  }, [client, read]);

  // the train turns while the read runs, still when it ended or when motion is to be reduced
  useEffect(() => {
    const c = canvas.current?.getContext("2d");
    if (!c || !view) return;
    const gears = layout(view.steps.length);
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const running = view.outcome === "running";
    let frame = 0;
    const tick = () => {
      if (running && !reduce) angle.current += 0.012;
      drawTrain(c, gears, latest.current?.steps ?? view.steps, angle.current);
      if (running && !reduce) frame = window.requestAnimationFrame(tick);
    };
    tick();
    return () => window.cancelAnimationFrame(frame);
  }, [view]);

  if (error && !view) return <main className="empty"><p className="error">{error}</p></main>;
  if (!view) return <main className="empty"><p className="muted">Opening the read…</p></main>;

  const now = view.steps.findIndex((s) => s.state === "running");
  const failedAt = view.steps.findIndex((s) => s.state === "failed");
  const shownAt = now >= 0 ? now : failedAt >= 0 ? failedAt : Math.max(0, view.steps.map((s) => s.state).lastIndexOf("done"));
  const step = view.steps[shownAt];

  return (
    <main className="read-screen" data-testid="read-screen" data-outcome={view.outcome}>
      <header className="topbar">
        <button type="button" className="link-button" onClick={() => goTo("#/")}>
          SchemaForge
        </button>
        <strong>
          Reading <span className="mono">{view.design_name}</span>
        </strong>
        <span className="muted push-right">{view.outcome}</span>
      </header>
      <div className="pad read-grid">
        <section className="machine" aria-label="The read, as a gear train">
          <canvas
            ref={canvas}
            width={WIDTH}
            height={HEIGHT}
            role="img"
            aria-label={`A train of meshing gears, one per step of the read; step ${shownAt + 1} of ${view.steps.length}, ${step?.name ?? ""}, is ${step?.state ?? ""}.`}
          />
          <div className="status">
            <span>
              step <b data-testid="step-no">{shownAt + 1}</b> of <b>{view.steps.length}</b>
            </span>
            <span>
              statements sent <b data-testid="sent">{view.sent}</b>
            </span>
            {view.limits.map((l) => (
              <span key={l} className="limit">
                {l}
              </span>
            ))}
            <span>
              time <b>{seconds(view.elapsed_ms)}</b>
            </span>
          </div>
        </section>
        <section className="logbook" aria-live="polite">
          <p className="kicker">
            {view.outcome === "stored" ? "Read stored" : view.outcome === "failed" ? "Read failed" : step?.state === "skipped" ? "Skipped" : "Now gathering"}
          </p>
          <h2 data-testid="now">
            {shownAt + 1}. {step?.name}
          </h2>
          <p>{step?.gathers}</p>
          <p className="muted">{step?.why}</p>
          {step?.last_statement ? <pre className="asks" data-testid="last-statement">{step.last_statement}</pre> : null}
          {step && step.counts.length > 0 ? (
            <div className="found">
              {step.counts.map((c) => (
                <div key={c.label}>
                  <b>{c.value}</b>
                  <span>{c.label}</span>
                </div>
              ))}
            </div>
          ) : null}
          {view.outcome === "stored" ? (
            <button type="button" className="primary" onClick={() => goTo(`#/${view.design}/tables`)}>
              Open the design
            </button>
          ) : null}
          {view.outcome === "failed" ? (
            <div className="failed" data-testid="read-error">
              <p className="error">
                <span aria-hidden="true">✕ </span>
                {view.error}
              </p>
              <button type="button" className="secondary" onClick={() => goTo(`#/new/${view.design}`)}>
                Read again
              </button>
            </div>
          ) : null}
        </section>
      </div>
      <ol className="read-steps pad" data-testid="read-steps">
        {view.steps.map((s, i) => (
          <li key={s.id} className={`step-${s.state}`} data-step={s.id} data-state={s.state} data-statements={s.statements}>
            <span className="n">{i + 1}</span>
            <span className="t">{s.name}</span>
            <span className="d">
              {s.state}
              {s.statements > 0 ? ` · ${s.statements} statements` : ""}
              {s.state === "skipped" || s.state === "failed" ? ` · ${s.why}` : ""}
            </span>
          </li>
        ))}
      </ol>
    </main>
  );
}
