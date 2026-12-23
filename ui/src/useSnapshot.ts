import { useEffect, useState } from "react";
import type { Snapshot } from "./types";

export type Connection = "connecting" | "live" | "lost";

/** Latest snapshot from the engine's event stream; the browser reconnects on its own. */
export function useSnapshot(): { snapshot: Snapshot | null; connection: Connection } {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [connection, setConnection] = useState<Connection>("connecting");

  useEffect(() => {
    const source = new EventSource("/api/stream");
    source.onmessage = (event) => {
      const next = JSON.parse(event.data) as Snapshot;
      if (!next.system) return;
      setSnapshot(next);
      setConnection("live");
    };
    source.onerror = () => setConnection("lost");
    return () => source.close();
  }, []);

  return { snapshot, connection };
}
