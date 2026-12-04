import media from "./generated/media.json";

export type FootageInfo = { width: number; height: number; fps: number | null; duration: number };

const footage = media.footage as Record<string, FootageInfo | undefined>;
const stills = (media as { stills?: Record<string, { width: number; height: number }> }).stills ?? {};
const audio = media.audio as Record<string, { duration: number } | undefined>;

export const mediaManifest = { footage: footage as Record<string, FootageInfo>, audio };

/** Size and length of a recording in footage/, or null when it has not been added yet. */
export function footageInfo(file: string): FootageInfo | null {
  const f = footage[file];
  return f && f.width && f.height ? f : null;
}

export function hasAudio(file: string): boolean {
  return Boolean(audio[file]);
}

/** Pixel size of a screenshot copied from docs/assets. */
export function stillInfo(file: string): { width: number; height: number } | null {
  return stills[file] ?? null;
}
