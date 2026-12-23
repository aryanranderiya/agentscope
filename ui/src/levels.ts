// One owner for "is this heavy?": the waterfall, the numbers and the tones all read these thresholds.

export type Level = "idle" | "ok" | "warn" | "high";

/** CPU in Activity Monitor's units (100 = one full core). */
const CPU_WARN = 50;
const CPU_HIGH = 200;
const CPU_IDLE = 2;

/** Memory as a share of physical memory. */
const MEMORY_WARN = 0.05;
const MEMORY_HIGH = 0.15;
const MEMORY_IDLE = 0.002;

export function cpuLevel(pct: number): Level {
  if (pct >= CPU_HIGH) return "high";
  if (pct >= CPU_WARN) return "warn";
  if (pct >= CPU_IDLE) return "ok";
  return "idle";
}

export function memoryLevel(bytes: number, physical: number): Level {
  const share = bytes / physical;
  if (share >= MEMORY_HIGH) return "high";
  if (share >= MEMORY_WARN) return "warn";
  if (share >= MEMORY_IDLE) return "ok";
  return "idle";
}

/** How far a value sits inside the green band, so quiet and busy-but-fine still read differently. */
export function okStrength(level: Level, value: number, warnAt: number): number {
  if (level !== "ok") return 1;
  return 0.35 + 0.65 * Math.min(1, value / warnAt);
}

export const CPU_WARN_AT = CPU_WARN;
export const MEMORY_WARN_SHARE = MEMORY_WARN;

export const LEVEL_COLORS: Record<Level, string> = {
  idle: "rgba(255, 255, 255, 0.07)",
  ok: "#30d158",
  warn: "#ffd60a",
  high: "#ff453a",
};
