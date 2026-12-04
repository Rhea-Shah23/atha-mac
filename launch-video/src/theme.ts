import { loadFont as loadGeist } from "@remotion/google-fonts/Geist";
import { loadFont as loadGeistMono } from "@remotion/google-fonts/GeistMono";
import type { FormatId } from "./story";

// One sans family (Geist, with its mono cut for code), one accent used only for Atha, one corner radius.
export const { fontFamily: sans } = loadGeist("normal", { weights: ["400", "500", "600", "700", "800"], subsets: ["latin"] });
export const { fontFamily: mono } = loadGeistMono("normal", { weights: ["400", "500"], subsets: ["latin"] });

export const C = {
  bg: "#0A0A0D",
  wall: "#0E0E12",
  wallLine: "#16161C",
  window: "#141418",
  chrome: "#1B1B21",
  panel: "#1F1F26",
  line: "rgba(255,255,255,0.07)",
  text: "#EDEDEA",
  muted: "#8E8E98",
  faint: "#5E5E68",
  banner: "rgba(36,36,44,0.97)",
  accent: "#8C8FFF", // Atha only
  accentInk: "#0B0B14",
  ok: "#6CCB8A",
  danger: "#F0717A",
};

/** The one corner radius, in desktop points (overlays use it scaled by 2). */
export const R = 12;
export const shadow = "0 1px 2px rgba(0,0,0,0.5), 0 8px 24px rgba(0,0,0,0.38), 0 28px 72px rgba(0,0,0,0.5)";
export const tight = "-0.015em";

export const OUT: Record<FormatId, { width: number; height: number }> = {
  "16x9": { width: 1920, height: 1080 },
  "9x16": { width: 1080, height: 1920 },
};

type Rect = { x: number; y: number; w: number; h: number };
/** Window placement per format. 9:16 tiles the windows on the right so a tall crop keeps everything in view. */
export const LAYOUT: Record<FormatId, { editor: Rect; browser: Rect; digest: Rect; codeSize: number; lineH: number; termH: number; switcher: { x: number; y: number } }> = {
  "16x9": {
    editor: { x: 640, y: 58, w: 782, h: 824 }, browser: { x: 300, y: 58, w: 1122, h: 824 }, digest: { x: 540, y: 126, w: 760, h: 650 },
    codeSize: 16, lineH: 27, termH: 150, switcher: { x: 1060, y: 270 },
  },
  "9x16": {
    editor: { x: 940, y: 54, w: 486, h: 830 }, browser: { x: 940, y: 54, w: 486, h: 830 }, digest: { x: 944, y: 104, w: 482, h: 720 },
    codeSize: 13.5, lineH: 23, termH: 128, switcher: { x: 1183, y: 400 },
  },
};

export const SCREEN = { w: 1440, h: 900 };
export const MENU_H = 32;
export const BANNER = { x: 1060, y: 42, w: 364, h: 88, gap: 10 };
/** Where the held counter digit sits in the menu bar (banners fly into it). */
export const COUNTER = { x: 1222, y: 16 };
