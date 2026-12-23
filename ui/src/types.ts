// Mirrors Sources/Engine/Snapshot.swift.

export type PressureLevel = "normal" | "warning" | "critical";
export type GroupKind = "agent" | "orphaned" | "app" | "terminal" | "system" | "other";

export interface CPUPoint {
  user: number;
  system: number;
}

export interface PressurePoint {
  pct: number;
  level: PressureLevel;
}

export interface SystemFigures {
  cpu: {
    userPct: number;
    systemPct: number;
    idlePct: number;
    threads: number;
    processes: number;
    history: CPUPoint[];
  };
  memory: {
    physicalBytes: number;
    usedBytes: number;
    appBytes: number;
    wiredBytes: number;
    compressedBytes: number;
    cachedFilesBytes: number;
    swapUsedBytes: number;
    pressurePct: number;
    pressureLevel: PressureLevel;
    history: PressurePoint[];
  };
  disk: { readBytesPerSec: number; writtenBytesPerSec: number };
  logicalCores: number;
  loadAverage: number[];
}

export interface ChatInfo {
  title: string;
  workspace?: string;
  link?: string;
}

export interface AgentInfo {
  tool: string;
  toolName: string;
  pid: number;
  sessionTitle?: string;
  status?: string;
  model?: string;
  costUsd?: number;
  contextPct?: number;
  workspace?: string;
  branch?: string;
  startedAt: number;
}

export interface Group {
  id: string;
  kind: GroupKind;
  title: string;
  subtitle?: string;
  icon: string;
  /** The agent's product name, for running and exited agents alike. */
  agentName?: string;
  chat?: ChatInfo;
  agent?: AgentInfo;
  folder?: string;
  cpuPct: number;
  memoryBytes: number;
  powerWatts: number;
  diskReadPerSec: number;
  diskWritePerSec: number;
  idleWakeupsPerSec: number;
  threads: number;
  processCount: number;
  /** Absent while the owner has stayed idle or small. */
  cpuHistory?: number[];
  memoryHistory?: number[];
  activity?: string;
}

export interface Proc {
  pid: number;
  ppid: number;
  name: string;
  role?: string;
  icon: string;
  groupId: string;
  isCommand: boolean;
  user: string;
  cpuPct: number;
  memoryBytes: number;
  powerWatts: number;
  diskReadPerSec: number;
  diskWritePerSec: number;
  threads: number;
  idleWakeupsPerSec: number;
  cwd?: string;
  command: string;
  startedAt: number;
  killable: boolean;
  /** Set for a container inside OrbStack; its pid is a made-up negative number. */
  containerId?: string;
  /** Absent while the process has stayed idle or small. */
  cpuHistory?: number[];
  memoryHistory?: number[];
}

export interface Snapshot {
  takenAt: number;
  intervalSec: number;
  complete: boolean;
  system: SystemFigures;
  groups: Group[];
  processes: Proc[];
}

export type Metric = "cpu" | "memory" | "energy" | "disk";
