import { useSyncExternalStore } from "react";

const query = window.matchMedia("(prefers-color-scheme: dark)");

export type Theme = "dark" | "light";

export function useTheme(): Theme {
  return useSyncExternalStore(
    (notify) => {
      query.addEventListener("change", notify);
      return () => query.removeEventListener("change", notify);
    },
    () => (query.matches ? "dark" : "light"),
  );
}
