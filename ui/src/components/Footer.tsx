import { bytesFooter, integer, rate } from "../format";
import type { Metric, SystemFigures } from "../types";
import { CPULoadGraph, PressureGraph } from "./Graph";

/** Activity Monitor's footer, measured from its window: a 580×90 box of three sections. */
const PRESSURE_GRAPH = { width: 189, height: 62 };
const CPU_GRAPH = { width: 178, height: 62 };

/** The CPU footer shows two decimals, the rest of the app one. */
const percent = (value: number) => `${value.toFixed(2)}%`;

export function Footer({ system, metric }: { system: SystemFigures; metric: Metric }) {
  return <footer className="am-footer">{panel(system, metric)}</footer>;
}

function panel(system: SystemFigures, metric: Metric) {
  const { cpu, memory, disk } = system;
  if (metric === "memory") {
    return (
      <div className="am-box">
        <GraphSection title="MEMORY PRESSURE">
          <PressureGraph history={memory.history} size={PRESSURE_GRAPH} />
        </GraphSection>
        <section className="am-list am-ruled">
          <Row label="Physical Memory:" value={bytesFooter(memory.physicalBytes)} />
          <Row label="Memory Used:" value={bytesFooter(memory.usedBytes)} />
          <Row label="Cached Files:" value={bytesFooter(memory.cachedFilesBytes)} />
          <Row label="Swap Used:" value={bytesFooter(memory.swapUsedBytes)} />
          <Notch row={1} />
        </section>
        <section className="am-list am-detail">
          <Row label="App Memory:" value={bytesFooter(memory.appBytes)} />
          <Row label="Wired Memory:" value={bytesFooter(memory.wiredBytes)} />
          <Row label="Compressed:" value={bytesFooter(memory.compressedBytes)} />
        </section>
      </div>
    );
  }
  if (metric === "disk") {
    return (
      <div className="am-box am-box-two">
        <section className="am-list am-ruled">
          <Row label="Data read/sec:" value={rate(disk.readBytesPerSec)} tone="blue" />
          <Row label="Data written/sec:" value={rate(disk.writtenBytesPerSec)} tone="red" />
        </section>
      </div>
    );
  }
  return (
    <div className="am-box am-box-cpu">
      <section className="am-list am-ruled">
        <Row label="System:" value={percent(cpu.systemPct)} tone="red" />
        <Row label="User:" value={percent(cpu.userPct)} tone="blue" />
        <Row label="Idle:" value={percent(cpu.idlePct)} />
      </section>
      <GraphSection title="CPU LOAD">
        <CPULoadGraph history={cpu.history} size={CPU_GRAPH} />
      </GraphSection>
      <section className="am-list am-ruled am-ruled-all">
        <Row label="Threads:" value={integer(cpu.threads)} />
        <Row label="Processes:" value={integer(cpu.processes)} />
      </section>
    </div>
  );
}

function GraphSection({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="am-graph-section">
      <div className="am-graph-title">{title}</div>
      <div className="am-graph-rule" />
      {children}
    </section>
  );
}

function Row({ label, value, tone }: { label: string; value: string; tone?: "red" | "blue" }) {
  return (
    <div className="am-row">
      <span>{label}</span>
      <span className={tone ? `am-value ${tone}` : "am-value"}>{value}</span>
    </div>
  );
}

/** The chevron on the divider that ties "Memory Used" to its breakdown on the right. */
function Notch({ row }: { row: number }) {
  return (
    <svg className="am-notch" style={{ top: 4 + row * 20 + 3 }} width="8" height="14" aria-hidden>
      <polyline points="7.5,0 1.5,7 7.5,14" />
    </svg>
  );
}
