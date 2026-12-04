import { Easing, interpolate } from "remotion";
import type { CameraKey } from "./types";

const ease = Easing.inOut(Easing.cubic);

/** Camera at a time in the raw recording: eased between keys, held before the first and after the last. */
export function cameraAt(keys: CameraKey[] | undefined, t: number): Omit<CameraKey, "t"> {
  if (!keys || keys.length === 0) return { x: 0.5, y: 0.5, zoom: 1 };
  const k = [...keys].sort((a, b) => a.t - b.t);
  if (t <= k[0].t) return k[0];
  const last = k[k.length - 1];
  if (t >= last.t) return last;
  const i = k.findIndex((key) => key.t > t);
  const a = k[i - 1];
  const b = k[i];
  const p = ease((t - a.t) / (b.t - a.t));
  return {
    x: interpolate(p, [0, 1], [a.x, b.x]),
    y: interpolate(p, [0, 1], [a.y, b.y]),
    // Zoom moves evenly in perceived size, not in raw scale.
    zoom: Math.exp(interpolate(p, [0, 1], [Math.log(a.zoom), Math.log(b.zoom)])),
  };
}

/** Where the recording sits in the viewport: scale and top-left offset, never showing past an edge. */
export function placement(cam: Omit<CameraKey, "t">, src: { width: number; height: number }, view: { w: number; h: number }) {
  const cover = Math.max(view.w / src.width, view.h / src.height);
  const scale = cover * Math.max(1, cam.zoom);
  const dw = src.width * scale;
  const dh = src.height * scale;
  const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));
  return {
    scale,
    left: clamp(view.w / 2 - cam.x * dw, view.w - dw, 0),
    top: clamp(view.h / 2 - cam.y * dh, view.h - dh, 0),
  };
}
