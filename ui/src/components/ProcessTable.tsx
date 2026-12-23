import { type CSSProperties, Fragment, useMemo } from "react";
import { shortPath, since } from "../format";
import { cpuLevel } from "../levels";
import { ancestry, chatTitle, COLUMNS, type ColumnId, type OwnedProc, ownerName, place, procTitle, type Sort, type SortColumn } from "../model";
import type { Group, Metric, Proc } from "../types";
import { Icon } from "./Icon";
import { HeaderCell, ICON_HEIGHT, type Selection, toneClass, useScrollToSelection } from "./Table";
import { WATERFALL_SAMPLES, Waterfall } from "./Waterfall";

/** The key an open process row is remembered by, beside the group ids in the same set. */
export const processKey = (pid: number) => `process:${pid}`;

interface Props {
  rows: OwnedProc[];
  hidden: number;
  /** Every process, to follow a row back to what started it. */
  all: Proc[];
  columns: ColumnId[];
  metric: Metric;
  physicalMemory: number;
  sort: Sort;
  selection: Selection;
  expanded: Set<string>;
  now: number;
  onSort: (column: SortColumn) => void;
  onSelect: (selection: Selection) => void;
  onToggle: (key: string) => void;
  onOwner: (groupId: string) => void;
  onShowAll: () => void;
  onContextMenu: (event: React.MouseEvent, target: Selection) => void;
}

/** One row per process, whoever owns it, heaviest first, with who started it alongside. */
export function ProcessTable(props: Props) {
  const { rows, columns, sort, onSort, expanded } = props;
  const template = useMemo(
    () =>
      ({
        "--columns": `minmax(0, 1fr) 128px minmax(0, 1fr) ${WATERFALL_SAMPLES + 16}px ${columns.map((c) => `${COLUMNS[c].width}px`).join(" ")}`,
      }) as CSSProperties,
    [columns],
  );
  const byPid = useMemo(() => new Map(props.all.map((p) => [p.pid, p])), [props.all]);
  const body = useScrollToSelection(props.selection);

  return (
    <div className="table" style={template}>
      <div className="table-head" role="row">
        <HeaderCell label="Process" column="name" sort={sort} onSort={onSort} align="left" />
        <HeaderCell label="Agent or App" column="agent" sort={sort} onSort={onSort} align="start" />
        <HeaderCell label="Chat" column="chat" sort={sort} onSort={onSort} align="start" />
        <span className="head-cell waterfall-head">{props.metric === "memory" ? "Memory" : "CPU"}, last 5 min</span>
        {columns.map((column) => (
          <HeaderCell key={column} label={COLUMNS[column].label} column={column} sort={sort} onSort={onSort} align="right" />
        ))}
      </div>
      <div className="table-body" ref={body} role="treegrid">
        {rows.map((row) => (
          <Fragment key={row.proc.pid}>
            <ProcessRow {...props} row={row} open={expanded.has(processKey(row.proc.pid))} />
            {expanded.has(processKey(row.proc.pid)) && <ProcessDetail proc={row.proc} chain={ancestry(row.proc, byPid)} />}
          </Fragment>
        ))}
        {rows.length === 0 && <div className="more">No matching processes</div>}
        {props.hidden > 0 && (
          <button type="button" className="more" onClick={props.onShowAll}>
            Show {props.hidden} more
          </button>
        )}
      </div>
    </div>
  );
}

function ProcessRow({
  row,
  open,
  columns,
  metric,
  physicalMemory,
  selection,
  now,
  onSelect,
  onToggle,
  onOwner,
  onContextMenu,
}: Props & { row: OwnedProc; open: boolean }) {
  const { proc, owner } = row;
  const selected = selection?.kind === "process" && selection.pid === proc.pid;
  const target: Selection = { kind: "process", pid: proc.pid };
  const quiet = metric === "cpu" && cpuLevel(proc.cpuPct) === "idle";
  return (
    <div
      className={`row flat${quiet ? " quiet" : ""}${selected ? " selected" : ""}`}
      data-key={`p:${proc.pid}`}
      onMouseDown={() => onSelect(target)}
      onClick={() => onToggle(processKey(proc.pid))}
      onContextMenu={(event) => onContextMenu(event, target)}
    >
      <span className="name-cell" title={proc.command || proc.name}>
        <span className={open ? "chevron open" : "chevron"} />
        <Icon iconKey={proc.icon} height={ICON_HEIGHT} />
        <span className="proc-name">{procTitle(proc)}</span>
        <span className="role">{place(row)}</span>
      </span>
      <Owner group={owner} onOwner={onOwner} />
      <span className="waterfall-cell">
        {metric === "memory" ? (
          <Waterfall values={proc.memoryHistory} kind="memory" physical={physicalMemory} />
        ) : (
          <Waterfall values={proc.cpuHistory} kind="cpu" physical={physicalMemory} />
        )}
      </span>
      {columns.map((column) => (
        <span key={column} className={`num${toneClass(column, proc.cpuPct, proc.memoryBytes, physicalMemory, true)}`}>
          {cell(column, proc, now)}
        </span>
      ))}
    </div>
  );
}

function cell(column: ColumnId, proc: Proc, now: number): string {
  if (column === "pid") return proc.containerId ? "" : String(proc.pid);
  if (column === "age") return since(proc.startedAt, now);
  return COLUMNS[column].format(COLUMNS[column].value(proc));
}

/** Which agent or app, and which chat; a click on either narrows the list to everything that owner is running. */
function Owner({ group, onOwner }: { group: Group; onOwner: (id: string) => void }) {
  const chat = chatTitle(group);
  const narrow = (event: React.MouseEvent) => {
    event.stopPropagation();
    onOwner(group.id);
  };
  return (
    <>
      <button type="button" className={group.agentName ? "owner-cell agent" : "owner-cell"} title={ownerName(group)} onClick={narrow}>
        <Icon iconKey={group.icon} height={14} />
        <span className="owner-title">{ownerName(group)}</span>
      </button>
      {chat ? (
        <button
          type="button"
          className="owner-cell agent"
          title={[chat, group.kind === "orphaned" ? group.subtitle : group.agent?.branch].filter(Boolean).join("\n")}
          onClick={narrow}
        >
          <span className="owner-title">{chat}</span>
          {group.kind === "orphaned" ? (
            <span className="role warn">agent exited</span>
          ) : (
            group.chat?.workspace && <span className="role">{group.chat.workspace}</span>
          )}
        </button>
      ) : (
        <span />
      )}
    </>
  );
}

function ProcessDetail({ proc, chain }: { proc: Proc; chain: Proc[] }) {
  return (
    <dl className="proc-detail facts">
      <div className="fact">
        <dt>Started by</dt>
        <dd className="chain">
          {chain.map((p) => (
            <span key={p.pid} title={p.command || p.name}>
              {procTitle(p)}
            </span>
          ))}
        </dd>
      </div>
      {proc.cwd && (
        <div className="fact">
          <dt>{proc.containerId ? "Project folder" : "Folder"}</dt>
          <dd>{shortPath(proc.cwd)}</dd>
        </div>
      )}
      <div className="fact command">
        <dt>{proc.containerId ? "Image" : "Command"}</dt>
        <dd>{proc.command || proc.name}</dd>
      </div>
    </dl>
  );
}
