import { useEffect, useRef } from "react";
import { CPU_WARN_AT, cpuLevel, LEVEL_COLORS, memoryLevel, MEMORY_WARN_SHARE, okStrength } from "../levels";

/** Samples shown: 150 at the engine's 2 s interval is the last 5 minutes, one pixel each. */
export const WATERFALL_SAMPLES = 150;
const HEIGHT = 14;

/** One row of the waterfall: a bar per sample, coloured by how heavy the owner was at that moment. */
export function Waterfall({ values, kind, physical }: { values?: number[]; kind: "cpu" | "memory"; physical: number }) {
  const canvas = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const context = canvas.current?.getContext("2d");
    if (!context) return;
    const scale = window.devicePixelRatio || 1;
    context.setTransform(scale, 0, 0, scale, 0, 0);
    context.clearRect(0, 0, WATERFALL_SAMPLES, HEIGHT);
    const recent = (values ?? []).slice(-WATERFALL_SAMPLES);
    const start = WATERFALL_SAMPLES - recent.length;
    recent.forEach((value, index) => {
      const level = kind === "cpu" ? cpuLevel(value) : memoryLevel(value, physical);
      const strength = kind === "cpu" ? okStrength(level, value, CPU_WARN_AT) : okStrength(level, value / physical, MEMORY_WARN_SHARE);
      context.globalAlpha = strength;
      context.fillStyle = LEVEL_COLORS[level];
      context.fillRect(start + index, 0, 1, HEIGHT);
    });
    context.globalAlpha = 1;
  }, [values, kind, physical]);

  const scale = window.devicePixelRatio || 1;
  return (
    <canvas
      ref={canvas}
      className="waterfall"
      width={WATERFALL_SAMPLES * scale}
      height={HEIGHT * scale}
      style={{ width: WATERFALL_SAMPLES, height: HEIGHT }}
      aria-hidden
    />
  );
}
