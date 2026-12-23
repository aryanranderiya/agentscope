import { useTheme } from "../theme";

/** Rex tiles are 59:46; every icon sits in a box of that shape so names line up whatever the icon. */
const TILE_RATIO = 59 / 46;

/** A process icon: a Rex tile ("r:node"), an app's own icon ("a:/…/X.app"), or the generic executable ("x"). */
export function Icon({ iconKey, height }: { iconKey: string; height: number }) {
  const theme = useTheme();
  const width = Math.round(height * TILE_RATIO);
  if (iconKey.startsWith("r:")) {
    return <img className="icon" src={`/icons/rex/${iconKey.slice(2)}.svg`} width={width} height={height} alt="" draggable={false} />;
  }
  const side = Math.round(height * 1.2);
  return (
    <span className="icon-box" style={{ width, height }}>
      <img
        src={`/api/icon?key=${encodeURIComponent(iconKey)}&theme=${theme}`}
        width={side}
        height={side}
        alt=""
        draggable={false}
      />
    </span>
  );
}
