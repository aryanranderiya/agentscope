import { useEffect, useState } from "react";
import type { Snapshot } from "./types";

export type Connection = "connecting" | "live" | "lost";

/** Latest snapshot from the engine's event stream, read only while the window can be seen. */
export function useSnapshot(): { snapshot: Snapshot | null; connection: Connection } {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [connection, setConnection] = useState<Connection>("connecting");

  useEffect(() => {
    let source: EventSource | null = null;
    const follow = () => {
      if (document.hidden) {
        source?.close();
        source = null;
      } else if (!source) {
        source = new EventSource("/api/stream");
        source.onmessage = (event) => {
          setSnapshot(JSON.parse(event.data) as Snapshot);
          setConnection("live");
        };
        source.onerror = () => setConnection("lost");
      }
    };
    follow();
    document.addEventListener("visibilitychange", follow);
    return () => {
      document.removeEventListener("visibilitychange", follow);
      source?.close();
    };
  }, []);

  return { snapshot, connection };
}
