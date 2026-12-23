import { type CSSProperties, Fragment, useEffect, useMemo, useRef } from "react";
import { shortPath, since } from "../format";
import {
  COLUMNS,
  type ColumnId,
  commandIcons,
  processTree,
  type Section,
  type SectionId,
  type Sort,
  type SortColumn,
} from "../model";
import type { Group, Proc } from "../types";
import { cpuLevel, type Level, memoryLevel } from "../levels";
import type { Metric } from "../types";
import { Icon } from "./Icon";
import { WATERFALL_SAMPLES, Waterfall } from "./Waterfall";

/** Every icon in the table is this tall, whatever the row. */
export const ICON_HEIGHT = 18;

export type Selection = { kind: "group"; id: string } | { kind: "process"; pid: number } | null;

export type Row =
  | { kind: "section"; section: Section }
  | { kind: "group"; group: Group; procs: Proc[]; open: boolean }
  | { kind: "detail"; group: Group }
  | { kind: "subhead"; key: string; label: string }
  | { kind: "proc"; proc: Proc; depth: number; dim: boolean }
  | { kind: "more"; section: Section };

/** Flattens sections into the rows the table draws, expanding the groups that are open. */
export function buildRows(sections: Section[], procsByGroup: Map<string, Proc[]>, expanded: Set<string>, sort: Sort): Row[] {
  const rows: Row[] = [];
  for (const section of sections) {
    rows.push({ kind: "section", section });
    for (const group of section.groups) {
      const procs = procsByGroup.get(group.id) ?? [];
      const open = expanded.has(group.id);
      rows.push({ kind: "group", group, procs, open });
      if (!open) continue;
      if (group.kind === "agent") {
        rows.push({ kind: "detail", group });
        const commands = procs.filter((p) => p.isCommand);
        const helpers = procs.filter((p) => !p.isCommand && p.pid !== group.agent?.pid);
        if (commands.length) rows.push({ kind: "subhead", key: `${group.id}:c`, label: "Commands" });
        for (const { proc, depth } of processTree(commands, sort)) rows.push({ kind: "proc", proc, depth, dim: false });
        if (helpers.length) rows.push({ kind: "subhead", key: `${group.id}:h`, label: "Helpers" });
        for (const { proc, depth } of processTree(helpers, sort)) rows.push({ kind: "proc", proc, depth, dim: true });
      } else {
        for (const { proc, depth } of processTree(procs, sort)) rows.push({ kind: "proc", proc, depth, dim: false });
      }
    }
    if (section.hidden > 0) rows.push({ kind: "more", section });
  }
  return rows;
}

interface Props {
  rows: Row[];
  columns: ColumnId[];
  metric: Metric;
  physicalMemory: number;
  sort: Sort;
  selection: Selection;
  now: number;
  onSort: (column: SortColumn) => void;
  onSelect: (selection: Selection) => void;
  onToggle: (groupId: string) => void;
  onShowAll: (section: SectionId) => void;
  onContextMenu: (event: React.MouseEvent, target: Selection) => void;
}

export function Table(props: Props) {
  const { rows, columns, sort, selection, onSort } = props;
  const template = useMemo(
    () =>
      ({
        "--columns": `minmax(0, 1fr) ${WATERFALL_SAMPLES + 16}px ${columns.map((c) => `${COLUMNS[c].width}px`).join(" ")}`,
      }) as CSSProperties,
    [columns],
  );
  const body = useScrollToSelection(selection);

  return (
    <div className="table" style={template}>
      <div className="table-head" role="row">
        <HeaderCell label="Name" column="name" sort={sort} onSort={onSort} align="left" />
        <span className="head-cell waterfall-head">{props.metric === "memory" ? "Memory" : "CPU"}, last 5 min</span>
        {columns.map((column) => (
          <HeaderCell key={column} label={COLUMNS[column].label} column={column} sort={sort} onSort={onSort} align="right" />
        ))}
      </div>
      <div className="table-body" ref={body} role="treegrid">
        {rows.map((row) => (
          <Fragment key={rowKey(row)}>{renderRow(row, props)}</Fragment>
        ))}
      </div>
    </div>
  );
}

/** Keeps the selected row in view as the arrow keys move it. */
export function useScrollToSelection(selection: Selection) {
  const body = useRef<HTMLDivElement>(null);
  const selectedKey = selection ? (selection.kind === "group" ? `g:${selection.id}` : `p:${selection.pid}`) : null;
  useEffect(() => {
    if (!selectedKey) return;
    body.current?.querySelector(`[data-key="${CSS.escape(selectedKey)}"]`)?.scrollIntoView({ block: "nearest" });
  }, [selectedKey]);
  return body;
}

function rowKey(row: Row): string {
  switch (row.kind) {
    case "section":
      return `s:${row.section.id}`;
    case "group":
      return `g:${row.group.id}`;
    case "detail":
      return `d:${row.group.id}`;
    case "subhead":
      return `h:${row.key}`;
    case "proc":
      return `p:${row.proc.pid}`;
    case "more":
      return `m:${row.section.id}`;
  }
}

export function HeaderCell({
  label,
  column,
  sort,
  onSort,
  align,
}: {
  label: string;
  column: SortColumn;
  sort: Sort;
  onSort: (column: SortColumn) => void;
  align: "left" | "right" | "owner";
}) {
  const active = sort.column === column;
  if (column === "pid") return <span className="head-cell right">{label}</span>;
  return (
    <button type="button" className={`head-cell ${align}${active ? " active" : ""}`} onClick={() => onSort(column)}>
      <span>{label}</span>
      {active && <span className={sort.descending ? "sort-arrow" : "sort-arrow up"} />}
    </button>
  );
}

function renderRow(row: Row, props: Props) {
  switch (row.kind) {
    case "section":
      return <SectionRow section={row.section} columns={props.columns} />;
    case "group":
      return <GroupRow row={row} {...props} />;
    case "detail":
      return <DetailRow group={row.group} now={props.now} />;
    case "subhead":
      return <div className="subhead">{row.label}</div>;
    case "proc":
      return <ProcRow row={row} {...props} />;
    case "more":
      return (
        <button type="button" className="more" onClick={() => props.onShowAll(row.section.id)}>
          Show {row.section.hidden} more
        </button>
      );
  }
}

function SectionRow({ section, columns }: { section: Section; columns: ColumnId[] }) {
  return (
    <div className="section-row">
      <span className="section-title">{section.title}</span>
      <span className="axis">
        <span>5m</span>
        <span>now</span>
      </span>
      {columns.map((column) => (
        <span key={column} className="num">
          {column === "pid" ? "" : COLUMNS[column].format(COLUMNS[column].value(section.totals))}
        </span>
      ))}
    </div>
  );
}

function GroupRow({
  row,
  columns,
  metric,
  physicalMemory,
  selection,
  onSelect,
  onToggle,
  onContextMenu,
}: Props & { row: Extract<Row, { kind: "group" }> }) {
  const { group, procs, open } = row;
  const selected = selection?.kind === "group" && selection.id === group.id;
  const isAgent = group.kind === "agent" || group.kind === "orphaned";
  const commands = isAgent ? commandIcons(procs) : [];
  const target: Selection = { kind: "group", id: group.id };
  return (
    <div
      className={`row group${isAgent ? " agent" : ""}${selected ? " selected" : ""}${open ? " open" : ""}`}
      data-key={`g:${group.id}`}
      onMouseDown={() => onSelect(target)}
      onClick={() => onToggle(group.id)}
      onContextMenu={(event) => onContextMenu(event, target)}
    >
      <span className="name-cell">
        <span className={open ? "chevron open" : "chevron"} />
        <Icon iconKey={group.icon} height={ICON_HEIGHT} />
        <span className="name-text">
          <span className="title">{group.title}</span>
          {isAgent && <Subtitle group={group} />}
        </span>
        {commands.length > 0 && (
          <span className="running" title={commands.map((c) => c.name).join(", ")}>
            {commands.slice(0, 4).map((c) => (
              <Icon key={c.icon} iconKey={c.icon} height={ICON_HEIGHT} />
            ))}
            {commands.length > 4 && <span className="running-more">+{commands.length - 4}</span>}
          </span>
        )}
        {!isAgent && <span className="count">{group.processCount}</span>}
      </span>
      <span className="waterfall-cell">
        {metric === "memory" ? (
          <Waterfall values={group.memoryHistory} kind="memory" physical={physicalMemory} />
        ) : (
          <Waterfall values={group.cpuHistory} kind="cpu" physical={physicalMemory} />
        )}
      </span>
      {columns.map((column) => (
        <span key={column} className={`num${toneClass(column, group.cpuPct, group.memoryBytes, physicalMemory, true)}`}>
          {column === "pid" ? (isAgent ? group.agent?.pid : "") : COLUMNS[column].format(COLUMNS[column].value(group))}
        </span>
      ))}
    </div>
  );
}

function Subtitle({ group }: { group: Group }) {
  if (group.kind === "orphaned") return <span className="subtitle warn">Agent exited · still running</span>;
  const agent = group.agent;
  const workspace = agent?.workspace && !group.title.endsWith(` in ${agent.workspace}`) ? agent.workspace : null;
  if (!workspace && !agent?.branch) return null;
  return (
    <span className="subtitle">
      {workspace}
      {agent?.branch && <span className="branch">{agent.branch}</span>}
    </span>
  );
}

function DetailRow({ group, now }: { group: Group; now: number }) {
  const agent = group.agent;
  if (!agent) return null;
  const reveal = () => group.folder && fetch(`/api/reveal?path=${encodeURIComponent(group.folder)}`, { method: "POST" });
  return (
    <div className="detail">
      <dl className="facts">
        <Fact label="Agent">{agent.toolName}</Fact>
        {agent.model && <Fact label="Model">{agent.model}</Fact>}
        {agent.contextPct !== undefined && <Fact label="Context">{Math.round(agent.contextPct)}%</Fact>}
        {agent.costUsd !== undefined && <Fact label="Cost">${agent.costUsd.toFixed(2)}</Fact>}
        <Fact label="Running">{since(agent.startedAt, now)}</Fact>
        {group.folder && (
          <Fact label="Folder">
            <button type="button" className="link" onClick={reveal} title="Show in Finder">
              {shortPath(group.folder)}
            </button>
          </Fact>
        )}
      </dl>
    </div>
  );
}

function Fact({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="fact">
      <dt>{label}</dt>
      <dd>{children}</dd>
    </div>
  );
}

function ProcRow({
  row,
  columns,
  physicalMemory,
  selection,
  onSelect,
  onContextMenu,
}: Props & { row: Extract<Row, { kind: "proc" }> }) {
  const { proc, depth, dim } = row;
  const selected = selection?.kind === "process" && selection.pid === proc.pid;
  const target: Selection = { kind: "process", pid: proc.pid };
  return (
    <div
      className={`row proc${dim ? " dim" : ""}${selected ? " selected" : ""}`}
      data-key={`p:${proc.pid}`}
      onMouseDown={() => onSelect(target)}
      onContextMenu={(event) => onContextMenu(event, target)}
      title={proc.command}
    >
      <span className="name-cell" style={{ paddingLeft: 44 + depth * 16 }}>
        <Icon iconKey={proc.icon} height={ICON_HEIGHT} />
        <span className="proc-name">{proc.name}</span>
        {proc.role && <span className="role">{proc.role}</span>}
      </span>
      <span />
      {columns.map((column) => (
        <span key={column} className={`num${toneClass(column, proc.cpuPct, proc.memoryBytes, physicalMemory, false)}`}>
          {column === "pid" ? proc.pid : COLUMNS[column].format(COLUMNS[column].value(proc))}
        </span>
      ))}
    </div>
  );
}

/** Colour for a CPU or Memory figure; owners show green too, processes only when they need attention. */
export function toneClass(column: ColumnId, cpu: number, memory: number, physical: number, showOk: boolean): string {
  let level: Level;
  if (column === "cpu") level = cpuLevel(cpu);
  else if (column === "memory") level = memoryLevel(memory, physical);
  else return "";
  if (level === "warn" || level === "high") return ` tone-${level}`;
  return showOk && level === "ok" ? " tone-ok" : "";
}
