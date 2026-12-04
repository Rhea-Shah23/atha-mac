import { spring } from "remotion";
import { FPS } from "./story";

export const clamp = (v: number, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, v));
export const lerp = (a: number, b: number, p: number) => a + (b - a) * p;
export const expoOut = (p: number) => (p >= 1 ? 1 : 1 - Math.pow(2, -10 * clamp(p)));
export const expoInOut = (p: number) => {
  p = clamp(p);
  if (p === 0 || p === 1) return p;
  return p < 0.5 ? Math.pow(2, 20 * p - 10) / 2 : (2 - Math.pow(2, -20 * p + 10)) / 2;
};
/** Progress of an ease-out-expo move that starts at t0 and lasts dur. */
export const moveP = (t: number, t0: number, dur: number) => expoOut((t - t0) / dur);

/** A spring that starts at t0. `bouncy` overshoots a little (banners); otherwise it settles cleanly. */
export function springAt(t: number, t0: number, bouncy = false): number {
  if (t < t0) return 0;
  return spring({
    frame: (t - t0) * FPS, fps: FPS,
    config: bouncy ? { damping: 13, stiffness: 190, mass: 0.75 } : { damping: 200, stiffness: 240 },
  });
}
