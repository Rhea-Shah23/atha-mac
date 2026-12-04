import type { FootageScene, Format, FormatId, Scene } from "./types";
import { config } from "./video.config";

export const sec = (s: number) => Math.round(s * config.fps);

export function sceneFrames(scene: Scene): number {
  if (scene.kind === "screen") return scene.clips.reduce((n, c) => n + sec(c.duration), 0);
  return sec(scene.duration);
}

export type TimelineEntry = { scene: Scene; from: number; frames: number };

export const timeline: TimelineEntry[] = (() => {
  let from = 0;
  return config.scenes.map((scene) => {
    const frames = sceneFrames(scene);
    const e = { scene, from, frames };
    from += frames;
    return e;
  });
})();

export const totalFrames = timeline.reduce((n, e) => n + e.frames, 0);

export function getFormat(id: FormatId): Format {
  const f = config.formats.find((x) => x.id === id);
  if (!f) throw new Error(`Unknown format ${id}`);
  return f;
}

export function footageScene(id: string): FootageScene {
  const s = config.scenes.find((x) => x.id === id);
  if (!s || s.kind !== "screen") throw new Error(`loopTo "${id}" must name a screen scene`);
  return s;
}

/** Problems worth fixing before a render. Printed in the studio console and by the render script. */
export function configWarnings(media: { footage: Record<string, { duration: number }> }): string[] {
  const w: string[] = [];
  const total = totalFrames / config.fps;
  if (total < 25 || total > 40) w.push(`Total length ${total.toFixed(1)} s is outside the planned 25 to 40 s.`);
  for (const s of config.scenes) {
    if (s.kind !== "screen") continue;
    const len = sceneFrames(s) / config.fps;
    for (const c of s.captions ?? []) {
      if ((c.to ?? len) > len + 0.01) w.push(`${s.id}: caption "${c.text.slice(0, 30)}" ends after the scene.`);
    }
    for (const c of s.clips) {
      if (c.kind !== "footage") continue;
      const info = media.footage[c.file];
      if (!info) { w.push(`${s.id}/${c.shot}: footage/${c.file} is missing, rendering a placeholder.`); continue; }
      const needed = c.in + c.duration * (c.speed ?? 1);
      if (c.in >= info.duration) w.push(`${s.id}/${c.shot}: in ${c.in} s is past the end of ${c.file} (${info.duration.toFixed(1)} s).`);
      else if (!c.out && needed > info.duration) w.push(`${s.id}/${c.shot}: needs ${c.file} up to ${needed.toFixed(1)} s but it is ${info.duration.toFixed(1)} s; the last frame will hold.`);
    }
  }
  return w;
}
