import { useCallback, useEffect, useMemo, useState } from "react";
import { ContextMenu, type MenuEntry } from "./components/ContextMenu";
import { Footer } from "./components/Footer";
import { buildRows, type Row, type Selection, Table } from "./components/Table";
import { buildSections, type ColumnId, defaultSort, type SectionId, type Sort, TAB_COLUMNS } from "./model";
import type { Metric, Proc, Snapshot } from "./types";
import { useSnapshot } from "./useSnapshot";

const TABS: { id: Metric; label: string }[] = [
  { id: "cpu", label: "CPU" },
  { id: "memory", label: "Memory" },
  { id: "energy", label: "Energy" },
  { id: "disk", label: "Disk" },
];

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

  const toggle = useCallback((id: string, open?: boolean) => {
    setExpanded((current) => {
      const next = new Set(current);
      if (open ?? !next.has(id)) next.add(id);
      else next.delete(id);
      return next;
    });
  }, []);

  useKeyboard(rows, selection, setSelection, toggle);

  const chooseTab = (tab: Metric) => {
    setMetric(tab);
    setSort(defaultSort(tab));
  };

  const sortBy = (column: ColumnId | "name") =>
    setSort((current) =>
      current.column === column ? { column, descending: !current.descending } : { column, descending: column !== "name" },
    );

  const openMenu = (event: React.MouseEvent, target: Selection) => {
    event.preventDefault();
    if (!snapshot || !target) return;
    setSelection(target);
    setMenu({ x: event.clientX, y: event.clientY, entries: menuFor(target, snapshot, procsByGroup) });
  };

  if (!snapshot) {
    return (
      <div className="window">
        <div className="loading">{connection === "lost" ? "Cannot reach the AgentScope engine" : "Reading processes…"}</div>
      </div>
    );
  }

  const agents = snapshot.groups.filter((g) => g.kind === "agent").length;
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
        <div className="segmented" role="tablist">
          {TABS.map((tab) => (
            <button
              type="button"
              role="tab"
              key={tab.id}
              aria-selected={metric === tab.id}
              className={metric === tab.id ? "segment active" : "segment"}
              onClick={() => chooseTab(tab.id)}
            >
              {tab.label}
            </button>
          ))}
        </div>
        <label className="search">
          <svg width="13" height="13" viewBox="0 0 13 13" aria-hidden>
            <circle cx="5.5" cy="5.5" r="4.25" />
            <line x1="8.6" y1="8.6" x2="12" y2="12" />
          </svg>
          <input type="search" placeholder="Search" value={filter} onChange={(event) => setFilter(event.target.value)} />
        </label>
      </header>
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
      <Footer system={snapshot.system} metric={metric} />
      {connection === "lost" && <div className="stale">Engine not responding; figures are stale</div>}
      {menu && <ContextMenu {...menu} onClose={() => setMenu(null)} />}
    </div>
  );
}

function menuFor(target: NonNullable<Selection>, snapshot: Snapshot, procsByGroup: Map<string, Proc[]>): MenuEntry[] {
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
      ...(proc.cwd ? [{ label: "Show Folder in Finder", action: () => reveal(proc.cwd as string) }] : []),
      { label: "Copy Command", action: () => copy(proc.command || proc.name) },
      { label: `Copy PID ${proc.pid}`, action: () => copy(String(proc.pid)) },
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
    ...(group.folder ? [{ label: "Show Folder in Finder", action: () => reveal(group.folder as string) }] : []),
    ...(group.agent?.branch ? [{ label: "Copy Branch", action: () => copy(group.agent?.branch ?? "") }] : []),
  ];
}

/** Arrow keys move through rows, right and left open and close a group, Escape clears the selection. */
function useKeyboard(
  rows: Row[],
  selection: Selection,
  setSelection: (selection: Selection) => void,
  toggle: (id: string, open?: boolean) => void,
) {
  useEffect(() => {
    const targets = rows.flatMap<NonNullable<Selection>>((row) =>
      row.kind === "group"
        ? [{ kind: "group", id: row.group.id }]
        : row.kind === "proc"
          ? [{ kind: "process", pid: row.proc.pid }]
          : [],
    );
    const index = targets.findIndex((t) =>
      t.kind === "group" ? selection?.kind === "group" && selection.id === t.id : selection?.kind === "process" && selection.pid === t.pid,
    );
    const onKey = (event: KeyboardEvent) => {
      if ((event.target as HTMLElement).tagName === "INPUT") return;
      if (event.key === "ArrowDown" || event.key === "ArrowUp") {
        event.preventDefault();
        const next = Math.max(0, Math.min(targets.length - 1, index + (event.key === "ArrowDown" ? 1 : -1)));
        setSelection(targets[next] ?? null);
      } else if ((event.key === "ArrowRight" || event.key === "ArrowLeft") && selection?.kind === "group") {
        toggle(selection.id, event.key === "ArrowRight");
      } else if (event.key === "Escape") {
        setSelection(null);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [rows, selection, setSelection, toggle]);
}
