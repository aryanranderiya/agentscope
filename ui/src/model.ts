import { bytesShort, integer, pct, rate, shortPath, watts } from "./format";
import type { Group, Metric, Proc } from "./types";

export type ColumnId = "cpu" | "memory" | "power" | "wakeups" | "threads" | "written" | "read" | "age" | "pid";

/** The figures both group rows and process rows carry, so one column definition serves both. */
export interface Figures {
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
  age: { label: "Running", width: 72, value: () => 0, format: () => "" },
  pid: { label: "PID", width: 60, value: () => 0, format: () => "" },
};

/** Columns per tab, primary figure first, as Activity Monitor orders them. */
export const TAB_COLUMNS: Record<Metric, ColumnId[]> = {
  cpu: ["cpu", "memory", "threads", "pid"],
  memory: ["memory", "cpu", "threads", "pid"],
  energy: ["power", "cpu", "wakeups", "pid"],
  disk: ["written", "read", "cpu", "pid"],
};

export type SortColumn = ColumnId | "name" | "agent" | "chat";

export interface Sort {
  column: SortColumn;
  descending: boolean;
}

export function defaultSort(metric: Metric): Sort {
  return { column: TAB_COLUMNS[metric][0], descending: true };
}

function byFigure(column: SortColumn, a: Figures, b: Figures): number {
  return column === "name" || column === "agent" || column === "chat" ? 0 : COLUMNS[column].value(a) - COLUMNS[column].value(b);
}

export const compareGroups = (sort: Sort) => (a: Group, b: Group) => {
  const order = sort.column === "name" ? a.title.localeCompare(b.title) : byFigure(sort.column, a, b);
  return sort.descending ? -order : order;
};

export const procTitle = (proc: Proc) => proc.role ?? proc.name;

export const compareProcs = (sort: Sort) => (a: Proc, b: Proc) => {
  let order: number;
  if (sort.column === "name") order = procTitle(a).localeCompare(procTitle(b));
  else if (sort.column === "pid") order = a.pid - b.pid;
  else if (sort.column === "age") order = b.startedAt - a.startedAt;
  else order = byFigure(sort.column, a, b);
  return sort.descending ? -order : order;
};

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

export function sum(rows: Figures[]): Figures {
  const total: Figures = {
    cpuPct: 0,
    memoryBytes: 0,
    powerWatts: 0,
    idleWakeupsPerSec: 0,
    threads: 0,
    diskWritePerSec: 0,
    diskReadPerSec: 0,
  };
  for (const g of rows) {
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
    pick("agents", "Agents", isAgentOwned),
    pick("apps", "Apps", SCOPE_TESTS.apps),
    pick("background", "Background", SCOPE_TESTS.system),
  ].filter((s) => s.groups.length > 0);
}

export type Scope = "all" | "agents" | "apps" | "system";

const isAgentOwned = (g: Group) => g.kind === "agent" || g.kind === "orphaned";

const SCOPE_TESTS: Record<Scope, (g: Group) => boolean> = {
  all: () => true,
  agents: isAgentOwned,
  apps: (g) => g.kind === "app",
  system: (g) => !isAgentOwned(g) && g.kind !== "app",
};

/** The process list's columns: how long a process has run matters more here than its thread count. */
export const PROCESS_COLUMNS: Record<Metric, ColumnId[]> = {
  cpu: ["cpu", "memory", "age", "pid"],
  memory: ["memory", "cpu", "age", "pid"],
  energy: ["power", "cpu", "age", "pid"],
  disk: ["written", "read", "cpu", "pid"],
};

/** The agent's product or the app; an exited agent keeps its name. */
export const ownerName = (owner: Group) => owner.agentName ?? owner.title;

/** The Conductor chat, or for an agent outside Conductor where it runs; empty for apps and the system. */
export const chatTitle = (owner: Group) => owner.chat?.title ?? (owner.agentName ? owner.title.replace(`${owner.agentName} in `, "") : "");

export interface OwnedProc {
  proc: Proc;
  owner: Group;
}

export interface ProcessFilter {
  scope: Scope;
  /** Only this group's processes, when set. */
  ownerId: string | null;
  text: string;
}

/** Every matching process in one list, heaviest first, each with the group responsible for it. */
export function flatProcesses(procs: Proc[], groups: Group[], filter: ProcessFilter, sort: Sort): OwnedProc[] {
  const owners = new Map(groups.map((g) => [g.id, g]));
  const query = filter.text.trim().toLowerCase();
  const order = compareProcs(sort);
  const byText = sort.column === "agent" ? ownerName : sort.column === "chat" ? chatTitle : null;
  return procs
    .flatMap((proc) => {
      const owner = owners.get(proc.groupId);
      return owner ? [{ proc, owner }] : [];
    })
    .filter(({ proc, owner }) => {
      if (filter.ownerId ? owner.id !== filter.ownerId : !SCOPE_TESTS[filter.scope](owner)) return false;
      if (!query) return true;
      return [proc.name, proc.role, proc.command, proc.cwd, String(proc.pid), owner.title, owner.subtitle, owner.agentName].some((text) =>
        text?.toLowerCase().includes(query),
      );
    })
    .sort((a, b) => {
      if (!byText) return order(a.proc, b.proc);
      const [left, right] = [byText(a.owner), byText(b.owner)];
      if (!left !== !right) return left ? -1 : 1;
      const byOwner = left.localeCompare(right) || a.owner.id.localeCompare(b.owner.id);
      return (sort.descending ? -byOwner : byOwner) || b.proc.cpuPct - a.proc.cpuPct;
    });
}

/** What started a process, outermost first, ending with the process itself. */
export function ancestry(proc: Proc, byPid: Map<number, Proc>): Proc[] {
  const chain = [proc];
  const seen = new Set([proc.pid]);
  let parent = byPid.get(proc.ppid);
  while (parent && parent.pid > 1 && !seen.has(parent.pid)) {
    chain.unshift(parent);
    seen.add(parent.pid);
    parent = byPid.get(parent.ppid);
  }
  return chain;
}

/** The last two folders of where a process runs, or nothing when that says little (an app, the system, the home folder). */
export function place({ proc, owner }: OwnedProc): string | null {
  if (proc.containerId) return proc.command.split("@")[0];
  const path = proc.cwd && shortPath(proc.cwd);
  if (!path?.startsWith("~/") || path.startsWith("~/Library/") || owner.kind === "app") return null;
  return path.split("/").slice(-2).join("/");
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
