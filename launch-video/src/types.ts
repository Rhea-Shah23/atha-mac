// Shapes for src/video.config.ts. Times inside a footage clip (in, out, camera, highlights, redactions) are
// seconds of the RAW recording, so changing a trim never shifts a zoom or a blur box off its target; in a
// still or simulated clip they are seconds from the clip's start. Positions are fractions of the content's
// width and height (0 = left/top, 1 = right/bottom).

export type CameraKey = {
  /** Seconds in the raw recording. Before the first key the first one holds, after the last the last one. */
  t: number;
  /** Point of the recording to center on (clamped so the frame never shows past the edge). */
  x: number;
  y: number;
  /** 1 = the recording just covers the frame. 2 = twice as close. */
  zoom: number;
};

export type Highlight = {
  from: number;
  to: number;
  /** ring: a circle (menu bar items). box: a rounded rectangle (banners, windows). click: a quick pulse at the cursor. */
  kind: "ring" | "box" | "click";
  x: number;
  y: number;
  /** ring and click: radius as a fraction of the recording's width. */
  r?: number;
  /** box: size as fractions of the recording's width and height, centered on x, y. */
  w?: number;
  h?: number;
};

export type Redaction = {
  /** Seconds in the raw recording; leave both out to cover the whole clip. */
  from?: number;
  to?: number;
  /** Top-left corner and size, as fractions of the recording. */
  x: number;
  y: number;
  w: number;
  h: number;
  /** solid is the safe default: nothing behind it can be recovered. */
  style?: "solid" | "blur";
  /** Why it is there, for whoever edits the config next. Not rendered. */
  note?: string;
};

type ClipCommon = {
  /** Shot id from PLAN.md. */
  shot: string;
  /** Seconds this clip lasts in the video. */
  duration: number;
  camera?: CameraKey[];
  highlights?: Highlight[];
  redactions?: Redaction[];
  /** Small label shown for the clip's first 1.5 s, for example "30 s later". */
  chip?: string;
};

/** A real screen recording. Times are seconds of the raw recording. */
export type FootageClip = ClipCommon & {
  kind: "footage";
  /** File name in launch-video/footage/. */
  file: string;
  /** What to record, shown on the placeholder when the file is missing. */
  needs: string;
  /** Trim in: seconds in the raw recording where this clip starts. */
  in: number;
  /** Optional trim out. If the clip runs out before `duration`, its last frame holds. */
  out?: number;
  /** Playback speed. Anything other than 1 shows a speed chip. Keep banner moments at 1. */
  speed?: number;
};

/** A window Atha rendered itself (docs/assets, made-up demo data). Times are seconds from the clip start. */
export type StillClip = ClipCommon & {
  kind: "still";
  /** File name in docs/assets/. */
  image: string;
};

/** A banner the simulated desktop shows. */
export type SimBanner = {
  /** Seconds from the clip start. */
  at: number;
  app: string;
  sender: string;
  body: string;
  /** Seconds on screen before Atha removes it (about 1 s in the real app). Leave out when it stays. */
  heldAfter?: number;
};

/** An animated Mac desktop that plays out what Atha does. Times are seconds from the clip start. */
export type SimClip = ClipCommon & {
  kind: "sim";
  sim: {
    /** Which window is in front, and when it changes. */
    front: { at: number; app: "editor" | "browser" }[];
    /** Atha's menu bar text over time, exactly as the app formats it ("Focus .8 · 1"). */
    menu: { at: number; text: string }[];
    /** A line typed into the editor, characters per second. */
    typing?: { from: number; cps: number };
    banners?: SimBanner[];
  };
};

export type Clip = FootageClip | StillClip | SimClip;

export type Caption = {
  /** Wrap words in *asterisks* to color them with the accent. */
  text: string;
  /** Seconds from the start of the scene. Defaults: the whole scene. */
  from?: number;
  to?: number;
};

export type FootageScene = {
  kind: "screen";
  id: string;
  /** Large hook text (first scene only, usually). */
  headline?: string;
  captions?: Caption[];
  clips: Clip[];
};

export type StatsScene = {
  kind: "stats";
  id: string;
  duration: number;
  kicker: string;
  stats: { value: string; label: string }[];
};

export type CloseScene = {
  kind: "close";
  id: string;
  duration: number;
  title: string;
  tagline: string;
  detail: string;
  link: string;
  handle: string;
  /** Id of the footage scene whose first frame the video ends on, so X's loop is seamless. */
  loopTo: string;
};

export type Scene = FootageScene | StatsScene | CloseScene;

export type Rect = { x: number; y: number; w: number; h: number };

export type FormatId = "4x5" | "16x9" | "1x1";

export type Format = {
  id: FormatId;
  composition: string;
  width: number;
  height: number;
  /** Where the screen recording is shown. */
  viewport: Rect;
  /** Where captions and the headline go. band: a dark strip below the footage. overlay: over the footage, on a dark pill. */
  captionArea: Rect;
  captionMode: "band" | "overlay";
  captionSize: number;
  headlineSize: number;
  chipSize: number;
  /** Scale for the stat and close cards relative to the 4:5 design. */
  cardScale: number;
};

export type VideoConfig = {
  fps: number;
  colors: { background: string; text: string; muted: string; accent: string; panel: string };
  /** Corner labels. Set one to null to hide it. */
  chips: { realFootage: string | null; still: string | null; simulated: string | null; showSpeed: boolean };
  /** A licensed track in launch-video/assets/audio/. null = silent video. */
  audio: { file: string; volume: number } | null;
  thumbnail: { format: FormatId; atSec: number; width: number; height: number };
  formats: Format[];
  scenes: Scene[];
};
