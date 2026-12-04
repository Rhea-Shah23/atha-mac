import { clamp, lerp, moveP } from "./ease";
import { CAMERA, type FormatId } from "./story";
import { OUT, SCREEN } from "./theme";

export type Cam = { x: number; y: number; w: number };

/** Camera at time t: cuts jump, moves ease out (expo). Between moves it creeps in a little so no shot is static. */
export function cameraAt(format: FormatId, t: number): Cam {
  const keys = CAMERA[format];
  let cam: Cam = { x: keys[0].x, y: keys[0].y, w: keys[0].w };
  let settled = keys[0].t;
  for (const k of keys.slice(1)) {
    if (t < k.t) break;
    if (k.cut) {
      cam = { x: k.x, y: k.y, w: k.w };
      settled = k.t;
      continue;
    }
    const dur = k.dur ?? 0.5;
    const p = moveP(t, k.t, dur);
    cam = { x: lerp(cam.x, k.x, p), y: lerp(cam.y, k.y, p), w: lerp(cam.w, k.w, p) };
    settled = k.t + dur;
  }
  const creep = 1 - 0.022 * clamp((t - settled) / 2.5, 0, 1.4);
  return { ...cam, w: cam.w * creep };
}

/** Scale and offset that put the camera's view of the desktop into the output frame, never past an edge. */
export function framing(format: FormatId, cam: Cam) {
  const out = OUT[format];
  const visW = Math.min(cam.w, SCREEN.w, (SCREEN.h * out.width) / out.height);
  const s = out.width / visW;
  const visH = out.height / s;
  const x0 = clamp(cam.x - visW / 2, 0, SCREEN.w - visW);
  const y0 = clamp(cam.y - visH / 2, 0, SCREEN.h - visH);
  return { s, tx: -x0 * s, ty: -y0 * s };
}
