import { bytesShort, integer, pct, rate, watts } from "./format";
import type { Group, Metric, Proc } from "./types";

export type ColumnId = "cpu" | "memory" | "power" | "wakeups" | "threads" | "written" | "read" | "pid";

/** The figures both group rows and process rows carry, so one column definition serves both. */
interface Figures {
  cpuPct: number;
  memoryBytes: number;
  powerWatts: number;
  idleWakeupsPerSec: number;
  threads: number;
  diskWritePerSec: number;
  diskReadPerSec: number;
}

interface Column {
  label: string;
  width: number;
  value: (row: Figures) => number;
  format: (value: number) => string;
}

export const COLUMNS: Record<ColumnId, Column> = {
  cpu: { label: "% CPU", width: 64, value: (r) => r.cpuPct, format: pct },
  memory: { label: "Memory", width: 84, value: (r) => r.memoryBytes, format: bytesShort },
  power: { label: "Power", width: 68, value: (r) => r.powerWatts, format: watts },
  wakeups: { label: "Idle Wake Ups", width: 96, value: (r) => r.idleWakeupsPerSec, format: (v) => integer(Math.round(v)) },
  threads: { label: "Threads", width: 64, value: (r) => r.threads, format: integer },
  written: { label: "Written/s", width: 84, value: (r) => r.diskWritePerSec, format: rate },
  read: { label: "Read/s", width: 84, value: (r) => r.diskReadPerSec, format: rate },
  pid: { label: "PID", width: 60, value: () => 0, format: () => "" },
};

/** Columns per tab, primary figure first, as Activity Monitor orders them. */
export const TAB_COLUMNS: Record<Metric, ColumnId[]> = {
  cpu: ["cpu", "memory", "threads", "pid"],
  memory: ["memory", "cpu", "threads", "pid"],
  energy: ["power", "cpu", "wakeups", "pid"],
  disk: ["written", "read", "cpu", "pid"],
};

export interface Sort {
  column: ColumnId | "name";
  descending: boolean;
}

export function defaultSort(metric: Metric): Sort {
  return { column: TAB_COLUMNS[metric][0], descending: true };
}

function compare(sort: Sort, nameA: string, nameB: string, a: Figures | null, b: Figures | null, pidA = 0, pidB = 0) {
  let order: number;
  if (sort.column === "name") order = nameA.localeCompare(nameB);
  else if (sort.column === "pid") order = pidA - pidB;
  else order = COLUMNS[sort.column].value(a as Figures) - COLUMNS[sort.column].value(b as Figures);
  return sort.descending ? -order : order;
}

export const compareGroups = (sort: Sort) => (a: Group, b: Group) => compare(sort, a.title, b.title, a, b);
export const compareProcs = (sort: Sort) => (a: Proc, b: Proc) => compare(sort, a.name, b.name, a, b, a.pid, b.pid);

export type SectionId = "agents" | "apps" | "background";

export interface Section {
  id: SectionId;
  title: string;
  groups: Group[];
  hidden: number;
  totals: Figures;
}

/** How many app and background rows show before "Show all"; agents always show in full. */
const COLLAPSED_LIMIT = 8;

function sum(groups: Group[]): Figures {
  const total: Figures = {
    cpuPct: 0,
    memoryBytes: 0,
    powerWatts: 0,
    idleWakeupsPerSec: 0,
    threads: 0,
    diskWritePerSec: 0,
    diskReadPerSec: 0,
  };
  for (const g of groups) {
    total.cpuPct += g.cpuPct;
    total.memoryBytes += g.memoryBytes;
    total.powerWatts += g.powerWatts;
    total.idleWakeupsPerSec += g.idleWakeupsPerSec;
    total.threads += g.threads;
    total.diskWritePerSec += g.diskWritePerSec;
    total.diskReadPerSec += g.diskReadPerSec;
  }
  return total;
}

export function buildSections(groups: Group[], sort: Sort, filter: string, showAll: Set<SectionId>): Section[] {
  const query = filter.trim().toLowerCase();
  const matches = (g: Group) =>
    !query ||
    [g.title, g.subtitle, g.folder, g.activity].some((text) => text?.toLowerCase().includes(query));
  const pick = (id: SectionId, title: string, test: (g: Group) => boolean): Section => {
    const all = groups.filter((g) => test(g) && matches(g)).sort(compareGroups(sort));
    const limit = id === "agents" || showAll.has(id) || query ? all.length : COLLAPSED_LIMIT;
    return { id, title, groups: all.slice(0, limit), hidden: all.length - Math.min(limit, all.length), totals: sum(all) };
  };
  return [
    pick("agents", "Agents", (g) => g.kind === "agent" || g.kind === "orphaned"),
    pick("apps", "Apps", (g) => g.kind === "app"),
    pick("background", "Background", (g) => g.kind === "system" || g.kind === "other" || g.kind === "terminal"),
  ].filter((s) => s.groups.length > 0);
}

export interface TreeRow {
  proc: Proc;
  depth: number;
}

/** A group's processes as a tree, parents before children, siblings in the table's sort. */
export function processTree(procs: Proc[], sort: Sort): TreeRow[] {
  const pids = new Set(procs.map((p) => p.pid));
  const children = new Map<number, Proc[]>();
  const roots: Proc[] = [];
  for (const proc of procs) {
    if (pids.has(proc.ppid) && proc.ppid !== proc.pid) {
      const list = children.get(proc.ppid) ?? [];
      list.push(proc);
      children.set(proc.ppid, list);
    } else {
      roots.push(proc);
    }
  }
  const order = compareProcs(sort);
  const rows: TreeRow[] = [];
  const visit = (proc: Proc, depth: number) => {
    rows.push({ proc, depth });
    for (const child of (children.get(proc.pid) ?? []).sort(order)) visit(child, depth + 1);
  };
  for (const root of roots.sort(order)) visit(root, 0);
  return rows;
}

/** Distinct icons of the commands an agent is running, busiest first. */
export function commandIcons(procs: Proc[]): { icon: string; name: string }[] {
  const seen = new Set<string>();
  return procs
    .filter((p) => p.isCommand && p.icon !== "x")
    .sort((a, b) => b.cpuPct - a.cpuPct)
    .filter((p) => !seen.has(p.icon) && seen.add(p.icon))
    .map((p) => ({ icon: p.icon, name: p.role ?? p.name }));
}
