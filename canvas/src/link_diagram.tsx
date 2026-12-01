// One drawing, used by the Table and the Map (docs/canvas_perspectives.xml, the link diagram): cards placed by
// src/diagram_layout.ts, one curved line per link, panned by dragging the background and zoomed by the wheel. Only the
// cards and lines in view are drawn. Dragging a card pins it where it is dropped, when the drawing allows pins.
import { useEffect, useMemo, useRef, useState } from "react";

import { type Box, CARD_WIDTH, HEAD_HEIGHT, ROW_HEIGHT, SHOWN_ROWS, inView } from "./diagram_layout.ts";

/** A row of a card: its text, and its cues, never by colour alone (a key's letters, a faint ring for nullable). */
export interface CardRow {
  id: string;
  text: string;
  detail?: string;
  key?: "PK" | "UQ" | "FK";
  joins?: boolean;
  nullable?: boolean;
}

export interface DiagramCard {
  id: string;
  title: string;
  subtitle?: string;
  rows: CardRow[];
  /** Drawn as the drawing's middle. */
  middle?: boolean;
  /** Its family's or namespace's colour index. */
  tint: number;
  /** Pinned by hand: drawn with a pin. */
  pinned?: boolean;
}

export interface DiagramLine {
  from: string;
  to: string;
  fromRow?: string;
  toRow?: string;
  label?: string;
}

/** A card being dragged: where the pointer took hold of it, and where it is now. */
interface Drag {
  id: string;
  dx: number;
  dy: number;
  x: number;
  y: number;
}

interface Props {
  cards: DiagramCard[];
  boxes: Map<string, Box>;
  lines: DiagramLine[];
  onOpen?: (id: string) => void;
  onPoint?: (card: string, row?: string) => void;
  onPin?: (id: string, x: number, y: number) => void;
  label: string;
}

/** Where a row's line lands on a card's edge. */
function anchor(box: Box, rowIndex: number | undefined, side: "left" | "right"): { x: number; y: number } {
  const y =
    rowIndex === undefined || rowIndex < 0 || rowIndex >= SHOWN_ROWS
      ? box.y + HEAD_HEIGHT / 2
      : box.y + HEAD_HEIGHT + rowIndex * ROW_HEIGHT + ROW_HEIGHT / 2;
  return { x: side === "left" ? box.x : box.x + box.w, y };
}

export function LinkDiagram({ cards, boxes, lines, onOpen, onPoint, onPin, label }: Props) {
  const [view, setView] = useState({ x: -40, y: -40, scale: 1 });
  const [size, setSize] = useState({ w: 1200, h: 800 });
  // the card being dragged: kept in a ref, so a quick move counts from its very first event, before React has drawn the
  // drag (a fast drag once opened the card instead of pinning it); the state only redraws it
  const drag = useRef<Drag | null>(null);
  const [dragging, setDragging] = useState<Drag | null>(null);
  const panning = useRef<{ x: number; y: number; vx: number; vy: number } | null>(null);
  const svg = useRef<SVGSVGElement | null>(null);
  // the drawing's size on screen: measured once it is there, then whenever it changes (the window resized), so what
  // is drawn always fills it; a ref measured on every render missed a resize no state change followed
  useEffect(() => {
    const el = svg.current;
    if (!el) return;
    // the border box, as toDrawing measures it, both when it is first drawn and on every change (a ResizeObserver's
    // contentRect leaves the border out, so the two would differ)
    const measure = () => {
      const r = el.getBoundingClientRect();
      setSize((s) => (Math.abs(r.width - s.w) > 1 || Math.abs(r.height - s.h) > 1 ? { w: r.width, h: r.height } : s));
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  const byId = useMemo(() => new Map(cards.map((c) => [c.id, c])), [cards]);
  const placed = (id: string): Box | undefined => {
    const box = boxes.get(id);
    if (box && dragging?.id === id) return { ...box, x: dragging.x, y: dragging.y };
    return box;
  };
  // the drawing's rectangle on screen, in the drawing's units: only what crosses it is drawn
  const shown: Box = { x: view.x, y: view.y, w: size.w / view.scale, h: size.h / view.scale };
  const visible = cards.filter((c) => {
    const box = placed(c.id);
    return box !== undefined && inView(box, shown);
  });
  const visibleIds = new Set(visible.map((c) => c.id));

  const toDrawing = (clientX: number, clientY: number) => {
    const rect = svg.current?.getBoundingClientRect();
    return { x: view.x + (clientX - (rect?.left ?? 0)) / view.scale, y: view.y + (clientY - (rect?.top ?? 0)) / view.scale };
  };
  const moveDrag = (clientX: number, clientY: number) => {
    const d = drag.current;
    if (!d) return;
    const at = toDrawing(clientX, clientY);
    drag.current = { ...d, x: at.x - d.dx, y: at.y - d.dy };
    setDragging(drag.current);
  };

  return (
    <svg
      ref={svg}
      className="diagram"
      role="img"
      aria-label={label}
      data-cards={visible.length}
      data-width={Math.round(size.w)}
      onWheel={(e) => {
        const at = toDrawing(e.clientX, e.clientY);
        const scale = Math.min(3, Math.max(0.15, view.scale * (e.deltaY < 0 ? 1.1 : 1 / 1.1)));
        setView({ scale, x: at.x - (at.x - view.x) * (view.scale / scale), y: at.y - (at.y - view.y) * (view.scale / scale) });
      }}
      onPointerDown={(e) => {
        if (e.target === e.currentTarget) {
          panning.current = { x: e.clientX, y: e.clientY, vx: view.x, vy: view.y };
          e.currentTarget.setPointerCapture(e.pointerId);
        }
      }}
      onPointerMove={(e) => {
        if (drag.current) {
          moveDrag(e.clientX, e.clientY);
        } else if (panning.current) {
          const p = panning.current;
          setView({ ...view, x: p.vx - (e.clientX - p.x) / view.scale, y: p.vy - (e.clientY - p.y) / view.scale });
        }
      }}
      onPointerUp={(e) => {
        // where the pointer is let go counts too, if no move came before it
        moveDrag(e.clientX, e.clientY);
        const d = drag.current;
        if (d) {
          const box = boxes.get(d.id);
          const moved = box !== undefined && (Math.abs(box.x - d.x) > 2 || Math.abs(box.y - d.y) > 2);
          // a card dragged is pinned where it is dropped; a card clicked is opened
          if (moved && onPin) onPin(d.id, Math.round(d.x), Math.round(d.y));
          else if (!moved && onOpen) onOpen(d.id);
        }
        drag.current = null;
        setDragging(null);
        panning.current = null;
      }}
    >
      <g transform={`scale(${view.scale}) translate(${-view.x} ${-view.y})`}>
        {lines.map((line, i) => {
          if (!visibleIds.has(line.from) && !visibleIds.has(line.to)) return null;
          const a = placed(line.from);
          const b = placed(line.to);
          if (!a || !b) return null;
          const fromCard = byId.get(line.from);
          const toCard = byId.get(line.to);
          const forward = a.x <= b.x;
          const start = anchor(a, fromCard?.rows.findIndex((r) => r.id === line.fromRow), forward ? "right" : "left");
          const end = anchor(b, toCard?.rows.findIndex((r) => r.id === line.toRow), forward ? "left" : "right");
          const bend = Math.max(60, Math.abs(end.x - start.x) / 2) * (forward ? 1 : -1);
          return (
            <g key={`${line.from}-${line.to}-${i}`} className="link">
              <path d={`M${start.x},${start.y} C${start.x + bend},${start.y} ${end.x - bend},${end.y} ${end.x},${end.y}`} />
              {line.label ? (
                <text x={(start.x + end.x) / 2} y={(start.y + end.y) / 2 - 4} className="link-label">
                  {line.label}
                </text>
              ) : null}
            </g>
          );
        })}
        {visible.map((card) => {
          const box = placed(card.id) as Box;
          return (
            <g
              key={card.id}
              transform={`translate(${box.x} ${box.y})`}
              className={`card tint-${card.tint % 6}${card.middle ? " middle" : ""}`}
              data-card={card.title}
              onPointerDown={(e) => {
                e.stopPropagation();
                const at = toDrawing(e.clientX, e.clientY);
                drag.current = { id: card.id, dx: at.x - box.x, dy: at.y - box.y, x: box.x, y: box.y };
                setDragging(drag.current);
                (e.currentTarget.ownerSVGElement as SVGSVGElement).setPointerCapture(e.pointerId);
              }}
            >
              <rect width={CARD_WIDTH} height={box.h} rx={8} className="card-body" />
              <rect width={CARD_WIDTH} height={HEAD_HEIGHT} rx={8} className="card-head" />
              <text x={10} y={19} className="card-title">
                {card.pinned ? "📌 " : ""}
                {card.title}
              </text>
              {card.subtitle ? (
                <text x={CARD_WIDTH - 10} y={19} className="card-subtitle" textAnchor="end">
                  {card.subtitle}
                </text>
              ) : null}
              {card.rows.slice(0, SHOWN_ROWS).map((row, i) => (
                <g
                  key={row.id}
                  transform={`translate(0 ${HEAD_HEIGHT + i * ROW_HEIGHT})`}
                  className={`card-row${row.joins ? " joins" : ""}`}
                  onPointerEnter={() => onPoint?.(card.id, row.id)}
                >
                  <text x={10} y={14} className="row-key">
                    {row.key ?? (row.nullable ? "○" : "")}
                  </text>
                  <text x={34} y={14} className="row-text">
                    {row.text}
                  </text>
                  {row.detail ? (
                    <text x={CARD_WIDTH - 10} y={14} className="row-detail" textAnchor="end">
                      {row.detail}
                    </text>
                  ) : null}
                </g>
              ))}
              {card.rows.length > SHOWN_ROWS ? (
                <text x={34} y={HEAD_HEIGHT + SHOWN_ROWS * ROW_HEIGHT + 14} className="row-more">
                  and {card.rows.length - SHOWN_ROWS} more
                </text>
              ) : null}
            </g>
          );
        })}
      </g>
    </svg>
  );
}
