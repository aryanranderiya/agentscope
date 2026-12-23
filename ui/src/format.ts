// Number formats follow Activity Monitor: binary units, "GB"/"MB", grouped integers.

const KB = 1024;
const MB = KB * 1024;
const GB = MB * 1024;

/** Footer style: always two decimals, e.g. "15.90 GB". */
export function bytesFooter(bytes: number): string {
  if (bytes >= GB) return `${(bytes / GB).toFixed(2)} GB`;
  if (bytes >= MB) return `${(bytes / MB).toFixed(1)} MB`;
  return `${Math.round(bytes / KB)} KB`;
}

/** Table style, e.g. "1.25 GB", "512.3 MB", "820 KB". */
export function bytesShort(bytes: number): string {
  if (bytes >= GB) return `${(bytes / GB).toFixed(2)} GB`;
  if (bytes >= MB) return `${(bytes / MB).toFixed(1)} MB`;
  if (bytes >= KB) return `${Math.round(bytes / KB)} KB`;
  return `${bytes} bytes`;
}

export function rate(bytesPerSec: number): string {
  if (bytesPerSec < 1) return "0 B/s";
  return `${bytesShort(bytesPerSec).replace(" bytes", " B")}/s`;
}

export function pct(value: number): string {
  return value.toFixed(1);
}

export function watts(value: number): string {
  if (value < 0.05) return "0.0 W";
  return `${value.toFixed(1)} W`;
}

export function integer(value: number): string {
  return value.toLocaleString("en-US");
}

export function since(epochSec: number, now: number): string {
  const seconds = Math.max(0, Math.floor(now - epochSec));
  if (seconds < 60) return `${seconds}s`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h ${minutes % 60}m`;
  return `${Math.floor(hours / 24)}d ${hours % 24}h`;
}

export function shortPath(path: string): string {
  return path.replace(/^\/Users\/[^/]+/, "~");
}
