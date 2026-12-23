import type { CPUPoint, PressurePoint } from "../types";

/** Activity Monitor's footer graphs: one pixel column per sample, newest on the right. */

interface Size {
  width: number;
  height: number;
}

/** Pixels between samples; Activity Monitor draws straight segments about this far apart. */
const STEP = 3;

/** The top edge of an area chart: straight segments between samples, newest at the right edge. */
function edge(values: number[], { width, height }: Size, max: number, step = STEP): string {
  const count = Math.min(values.length, Math.floor(width / step) + 1);
  const points = values.slice(-count);
  const start = width - (points.length - 1) * step;
  const y = (v: number) => (height - 0.5 - (Math.min(v, max) / max) * (height - 1)).toFixed(2);
  return points.map((v, i) => `${(start + i * step).toFixed(2)},${y(v)}`).join(" ");
}

function area(values: number[], size: Size, max: number, step = STEP): string {
  const line = edge(values, size, max, step);
  const firstX = line.split(",")[0];
  return `${firstX},${size.height} ${line} ${size.width},${size.height}`;
}

export function PressureGraph({ history, size }: { history: PressurePoint[]; size: Size }) {
  const points = history;
  const level = points.at(-1)?.level ?? "normal";
  return (
    <svg className="am-graph" width={size.width} height={size.height} aria-hidden>
      <defs>
        <linearGradient id={`pressure-${level}`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" className={`am-pressure-${level} top`} />
          <stop offset="1" className={`am-pressure-${level} bottom`} />
        </linearGradient>
      </defs>
      <polygon points={area(points.map((p) => p.pct), size, 100)} fill={`url(#pressure-${level})`} />
      <polyline points={edge(points.map((p) => p.pct), size, 100)} className={`am-pressure-edge ${level}`} fill="none" />
    </svg>
  );
}

export function CPULoadGraph({ history, size }: { history: CPUPoint[]; size: Size }) {
  const points = history;
  const total = points.map((p) => p.user + p.system);
  const system = points.map((p) => p.system);
  return (
    <svg className="am-graph" width={size.width} height={size.height} aria-hidden>
      <polygon points={area(total, size, 100)} className="am-cpu-user-fill" />
      <polygon points={area(system, size, 100)} className="am-cpu-system-fill" />
      <polyline points={edge(total, size, 100)} className="am-cpu-user-line" />
      <polyline points={edge(system, size, 100)} className="am-cpu-system-line" />
    </svg>
  );
}
