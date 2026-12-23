import { useCallback, useEffect, useMemo, useState } from "react";
import { ContextMenu, type MenuEntry } from "./components/ContextMenu";
import { Footer } from "./components/Footer";
import { ProcessTable, processKey } from "./components/ProcessTable";
import { buildRows, type Row, type Selection, Table } from "./components/Table";
import {
  buildSections,
  defaultSort,
  flatProcesses,
  PROCESS_COLUMNS,
  type Scope,
  type SectionId,
  type Sort,
  type SortColumn,
  sum,
  TAB_COLUMNS,
} from "./model";
import { bytesShort, integer, pct } from "./format";
import type { Group, Metric, Proc, Snapshot } from "./types";
import { useSnapshot } from "./useSnapshot";

const TABS: { id: Metric; label: string }[] = [
  { id: "cpu", label: "CPU" },
  { id: "memory", label: "Memory" },
  { id: "energy", label: "Energy" },
  { id: "disk", label: "Disk" },
];

type View = "processes" | "owners";

const VIEWS: { id: View; label: string }[] = [
  { id: "processes", label: "Processes" },
  { id: "owners", label: "By Owner" },
];

const SCOPES: { id: Scope; label: string }[] = [
  { id: "all", label: "All" },
  { id: "agents", label: "Agents" },
  { id: "apps", label: "Apps" },
  { id: "system", label: "System" },
];

/** Rows drawn before "Show more"; past this every process is idle. */
const PROCESS_LIMIT = 100;

interface NativeBridge {
  webkit?: { messageHandlers?: { window?: { postMessage: (message: string) => void } } };
}

/** In the native app the toolbar is the title bar: empty space drags the window, a double click zooms it. */
function postToWindow(message: string) {
  (window as unknown as NativeBridge).webkit?.messageHandlers?.window?.postMessage(message);
}

function isToolbarBackground(event: React.MouseEvent) {
  return !(event.target as HTMLElement).closest("button, input");
}

async function signal(pids: number[], kind: "TERM" | "KILL") {
  for (const pid of pids) await fetch(`/api/signal?pid=${pid}&signal=${kind}`, { method: "POST" });
}

export function App() {
  const { snapshot, connection } = useSnapshot();
  const [view, setView] = useState<View>("processes");
  const [scope, setScope] = useState<Scope>("all");
  const [ownerId, setOwnerId] = useState<string | null>(null);
  const [showAllProcesses, setShowAllProcesses] = useState(false);
  const [metric, setMetric] = useState<Metric>("cpu");
  const [sort, setSort] = useState<Sort>(defaultSort("cpu"));
  const [filter, setFilter] = useState("");
  const [expanded, setExpanded] = useState<Set<string>>(new Set());
  const [showAll, setShowAll] = useState<Set<SectionId>>(new Set());
  const [selection, setSelection] = useState<Selection>(null);
  const [menu, setMenu] = useState<{ x: number; y: number; entries: MenuEntry[] } | null>(null);

  const procsByGroup = useMemo(() => {
    const map = new Map<string, Proc[]>();
    for (const proc of snapshot?.processes ?? []) {
      const list = map.get(proc.groupId) ?? [];
      list.push(proc);
      map.set(proc.groupId, list);
    }
    return map;
  }, [snapshot]);

  const rows = useMemo<Row[]>(() => {
    if (!snapshot) return [];
    return buildRows(buildSections(snapshot.groups, sort, filter, showAll), procsByGroup, expanded, sort);
  }, [snapshot, sort, filter, showAll, procsByGroup, expanded]);

  const processes = useMemo(
    () =>
      snapshot
        ? flatProcesses(snapshot.processes, snapshot.groups, { scope, ownerId, text: filter }, sort)
        : [],
    [snapshot, scope, ownerId, filter, sort],
  );
  const shownProcesses = useMemo(
    () => (showAllProcesses ? processes : processes.slice(0, PROCESS_LIMIT)),
    [processes, showAllProcesses],
  );
  const targets = useMemo<NonNullable<Selection>[]>(
    () => (view === "processes" ? shownProcesses.map(({ proc }) => ({ kind: "process", pid: proc.pid })) : rowTargets(rows)),
    [view, shownProcesses, rows],
  );

  const toggle = useCallback((id: string, open?: boolean) => {
    setExpanded((current) => {
      const next = new Set(current);
      if (open ?? !next.has(id)) next.add(id);
      else next.delete(id);
      return next;
    });
  }, []);

  useKeyboard(targets, selection, setSelection, toggle);

  const chooseTab = (tab: Metric) => {
    setMetric(tab);
    setSort(defaultSort(tab));
  };

  const chooseView = (next: View) => {
    setView(next);
    setSort(defaultSort(metric));
    setSelection(null);
  };

  const chooseScope = (next: Scope) => {
    setScope(next);
    setOwnerId(null);
  };

  const showOwner = (id: string) => {
    setOwnerId(id);
    setSelection(null);
    setView("processes");
  };

  const sortBy = (column: SortColumn) =>
    setSort((current) =>
      current.column === column ? { column, descending: !current.descending } : { column, descending: column !== "name" && column !== "agent" && column !== "chat" },
    );

  const openMenu = (event: React.MouseEvent, target: Selection) => {
    event.preventDefault();
    if (!snapshot || !target) return;
    setSelection(target);
    setMenu({ x: event.clientX, y: event.clientY, entries: menuFor(target, snapshot, procsByGroup, showOwner) });
  };

  if (!snapshot) {
    return (
      <div className="window">
        <div className="loading">{connection === "lost" ? "Cannot reach the AgentScope engine" : "Reading processes…"}</div>
      </div>
    );
  }

  const agents = snapshot.groups.filter((g) => g.kind === "agent").length;
  const owner = ownerId ? snapshot.groups.find((g) => g.id === ownerId) : undefined;
  const totals = sum(processes.map(({ proc }) => proc));
  return (
    <div className="window">
      <header
        className="toolbar"
        onMouseDown={(event) => event.button === 0 && isToolbarBackground(event) && postToWindow("drag")}
        onDoubleClick={(event) => isToolbarBackground(event) && postToWindow("zoom")}
      >
        <div className="toolbar-title">
          <span className="app-name">AgentScope</span>
          <span className="app-sub">{agents === 1 ? "1 agent" : `${agents} agents`}</span>
        </div>
        <Segmented options={TABS} value={metric} onChange={chooseTab} />
        <label className="search">
          <svg width="13" height="13" viewBox="0 0 13 13" aria-hidden>
            <circle cx="5.5" cy="5.5" r="4.25" />
            <line x1="8.6" y1="8.6" x2="12" y2="12" />
          </svg>
          <input type="search" placeholder="Search" value={filter} onChange={(event) => setFilter(event.target.value)} />
        </label>
      </header>
      <div className="viewbar">
        <Segmented options={VIEWS} value={view} onChange={chooseView} />
        {view === "processes" && (
          <>
            <Segmented options={SCOPES} value={ownerId ? null : scope} onChange={chooseScope} />
            {ownerId && (
              <button type="button" className="owner-chip" title="Show every process again" onClick={() => setOwnerId(null)}>
                {owner?.title ?? "Owner has exited"}
                <svg width="8" height="8" viewBox="0 0 8 8" aria-hidden>
                  <path d="M1 1l6 6M7 1l-6 6" />
                </svg>
              </button>
            )}
            <span className="view-totals">
              {integer(processes.length)} processes, {pct(totals.cpuPct)}% CPU, {bytesShort(totals.memoryBytes)}
            </span>
          </>
        )}
      </div>
      {view === "processes" ? (
        <ProcessTable
          rows={shownProcesses}
          hidden={processes.length - shownProcesses.length}
          all={snapshot.processes}
          columns={PROCESS_COLUMNS[metric]}
          metric={metric}
          physicalMemory={snapshot.system.memory.physicalBytes}
          sort={sort}
          selection={selection}
          expanded={expanded}
          now={snapshot.takenAt}
          onSort={sortBy}
          onSelect={setSelection}
          onToggle={toggle}
          onOwner={showOwner}
          onShowAll={() => setShowAllProcesses(true)}
          onContextMenu={openMenu}
        />
      ) : (
      <Table
        rows={rows}
        columns={TAB_COLUMNS[metric]}
        metric={metric}
        physicalMemory={snapshot.system.memory.physicalBytes}
        sort={sort}
        selection={selection}
        now={snapshot.takenAt}
        onSort={sortBy}
        onSelect={setSelection}
        onToggle={toggle}
        onShowAll={(section) => setShowAll((current) => new Set(current).add(section))}
        onContextMenu={openMenu}
      />
      )}
      <Footer system={snapshot.system} metric={metric} />
      {connection === "lost" && <div className="stale">Engine not responding; figures are stale</div>}
      {menu && <ContextMenu {...menu} onClose={() => setMenu(null)} />}
    </div>
  );
}

function Segmented<T extends string>({
  options,
  value,
  onChange,
}: {
  options: { id: T; label: string }[];
  value: T | null;
  onChange: (value: T) => void;
}) {
  return (
    <div className="segmented" role="tablist">
      {options.map((option) => (
        <button
          type="button"
          role="tab"
          key={option.id}
          aria-selected={value === option.id}
          className={value === option.id ? "segment active" : "segment"}
          onClick={() => onChange(option.id)}
        >
          {option.label}
        </button>
      ))}
    </div>
  );
}

function openChat(owner: Group | undefined): MenuEntry[] {
  if (!owner?.chat?.link) return [];
  const url = `/api/open-chat?owner=${encodeURIComponent(owner.id)}`;
  return [{ label: "Open Chat in Conductor", action: () => fetch(url, { method: "POST" }) }];
}

function menuFor(
  target: NonNullable<Selection>,
  snapshot: Snapshot,
  procsByGroup: Map<string, Proc[]>,
  showOwner: (id: string) => void,
): MenuEntry[] {
  const copy = (text: string) => navigator.clipboard.writeText(text);
  const reveal = (path: string) => fetch(`/api/reveal?path=${encodeURIComponent(path)}`, { method: "POST" });
  if (target.kind === "process") {
    const proc = snapshot.processes.find((p) => p.pid === target.pid);
    if (!proc) return [];
    return [
      ...(proc.killable
        ? [
            { label: "Quit", action: () => signal([proc.pid], "TERM") },
            { label: "Force Quit", action: () => signal([proc.pid], "KILL"), danger: true },
            "separator" as const,
          ]
        : []),
      ...(proc.containerId
        ? [
            {
              label: "Stop Container",
              action: () => fetch(`/api/stop-container?id=${proc.containerId}`, { method: "POST" }),
              danger: true,
            },
            "separator" as const,
          ]
        : []),
      ...openChat(snapshot.groups.find((g) => g.id === proc.groupId)),
      { label: "Show Everything From This Owner", action: () => showOwner(proc.groupId) },
      ...(proc.cwd ? [{ label: "Show Folder in Finder", action: () => reveal(proc.cwd as string) }] : []),
      { label: proc.containerId ? "Copy Image Name" : "Copy Command", action: () => copy(proc.command || proc.name) },
      ...(proc.containerId ? [] : [{ label: `Copy PID ${proc.pid}`, action: () => copy(String(proc.pid)) }]),
    ];
  }
  const group = snapshot.groups.find((g) => g.id === target.id);
  if (!group) return [];
  const procs = procsByGroup.get(group.id) ?? [];
  const commands = procs.filter((p) => p.isCommand && p.killable).map((p) => p.pid);
  const everything = procs.filter((p) => p.killable && p.pid !== group.agent?.pid).map((p) => p.pid);
  const stop = group.kind === "agent" ? commands : everything;
  return [
    ...(stop.length
      ? [
          {
            label: group.kind === "agent" ? `Stop ${stop.length} Command${stop.length === 1 ? "" : "s"}` : "Quit All",
            action: () => signal(stop, "TERM"),
          },
          "separator" as const,
        ]
      : []),
    ...openChat(group),
    { label: "Show Its Processes", action: () => showOwner(group.id) },
    ...(group.folder ? [{ label: "Show Folder in Finder", action: () => reveal(group.folder as string) }] : []),
    ...(group.agent?.branch ? [{ label: "Copy Branch", action: () => copy(group.agent?.branch ?? "") }] : []),
  ];
}

function rowTargets(rows: Row[]): NonNullable<Selection>[] {
  return rows.flatMap<NonNullable<Selection>>((row) =>
    row.kind === "group"
      ? [{ kind: "group", id: row.group.id }]
      : row.kind === "proc"
        ? [{ kind: "process", pid: row.proc.pid }]
        : [],
  );
}

/** Arrow keys move through rows, right and left open and close one, Escape clears the selection. */
function useKeyboard(
  targets: NonNullable<Selection>[],
  selection: Selection,
  setSelection: (selection: Selection) => void,
  toggle: (id: string, open?: boolean) => void,
) {
  useEffect(() => {
    const index = targets.findIndex((t) =>
      t.kind === "group" ? selection?.kind === "group" && selection.id === t.id : selection?.kind === "process" && selection.pid === t.pid,
    );
    const onKey = (event: KeyboardEvent) => {
      if ((event.target as HTMLElement).tagName === "INPUT") return;
      if (event.key === "ArrowDown" || event.key === "ArrowUp") {
        event.preventDefault();
        const next = Math.max(0, Math.min(targets.length - 1, index + (event.key === "ArrowDown" ? 1 : -1)));
        setSelection(targets[next] ?? null);
      } else if ((event.key === "ArrowRight" || event.key === "ArrowLeft") && selection) {
        toggle(selection.kind === "group" ? selection.id : processKey(selection.pid), event.key === "ArrowRight");
      } else if (event.key === "Escape") {
        setSelection(null);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [targets, selection, setSelection, toggle]);
}
