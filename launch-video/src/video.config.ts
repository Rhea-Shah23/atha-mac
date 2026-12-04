import type { VideoConfig } from "./types";

// Everything you see and when you see it lives here: copy, timing, trims, speed, zoom, highlights and
// blur boxes. Components only read this file. Times inside a clip are seconds of the raw recording.
//
// TODO after recording: every `in`, camera `t`, highlight and position below is a first guess for a
// Retina recording of the whole screen (banners top right, Atha in the menu bar near the right). Scrub
// each take in `npm run dev`, then set the real times and positions. Check the logged decision in
// Atha's Review window before using a take.

const BANNER = { x: 0.868, y: 0.075, w: 0.25, h: 0.085 }; // a macOS banner, top right
const MENU_ITEM = { x: 0.83, y: 0.013 }; // Atha's menu bar text, e.g. "Focus .8 · 1"

export const config: VideoConfig = {
  fps: 30,
  colors: {
    background: "#0A0A10",
    text: "#FFFFFF",
    muted: "#A9ACC8",
    accent: "#8C8FFF", // the logo's indigo, lifted for contrast on near-black
    panel: "#16161F",
  },
  chips: { realFootage: "Real screen recording", showSpeed: true },
  audio: null, // e.g. { file: "track.mp3", volume: 0.6 } once a licensed track is in assets/audio/
  thumbnail: { format: "16x9", atSec: 1.0, width: 1280, height: 720 },

  formats: [
    {
      id: "4x5", composition: "Launch-4x5", width: 1080, height: 1350,
      viewport: { x: 0, y: 0, w: 1080, h: 1000 },
      captionArea: { x: 72, y: 1000, w: 936, h: 350 }, captionMode: "band",
      captionSize: 52, headlineSize: 80, chipSize: 28, cardScale: 1,
    },
    {
      id: "16x9", composition: "Launch-16x9", width: 1920, height: 1080,
      viewport: { x: 0, y: 0, w: 1920, h: 1080 },
      captionArea: { x: 180, y: 770, w: 1560, h: 250 }, captionMode: "overlay",
      captionSize: 54, headlineSize: 76, chipSize: 28, cardScale: 0.86,
    },
    {
      id: "1x1", composition: "Launch-1x1", width: 1080, height: 1080,
      viewport: { x: 0, y: 0, w: 1080, h: 770 },
      captionArea: { x: 64, y: 770, w: 952, h: 310 }, captionMode: "band",
      captionSize: 46, headlineSize: 68, chipSize: 26, cardScale: 0.8,
    },
  ],

  scenes: [
    // 0.0 to 2.0: the hook. The best shot first: a Slack banner lands over VS Code and is gone.
    {
      kind: "footage", id: "hook",
      headline: "My Mac can tell when I'm focused.",
      clips: [{
        file: "01_hold_vscode.mov", shot: "S1",
        needs: "VS Code at Focus .7+, casual Slack DM arrives and is held (same take as S3)",
        in: 14.6, duration: 2.0,
        camera: [{ t: 14.6, x: 0.86, y: 0.12, zoom: 2.2 }],
        highlights: [{ from: 16.2, to: 16.6, kind: "ring", ...MENU_ITEM, r: 0.03 }],
        redactions: [],
      }],
    },
    // 2.0 to 5.0: the problem.
    {
      kind: "footage", id: "problem",
      captions: [{ text: "Every ping pulls you out. Do\u00A0Not\u00A0Disturb also hides the ones that matter." }],
      clips: [{
        file: "01_hold_vscode.mov", shot: "S2",
        needs: "Typing in VS Code before the banner arrives (same take as S3)",
        in: 8.0, duration: 3.0,
        camera: [{ t: 8.0, x: 0.5, y: 0.5, zoom: 1.0 }, { t: 11.0, x: 0.45, y: 0.45, zoom: 1.25 }],
        redactions: [],
      }],
    },
    // 5.0 to 10.0: contrast, part 1. Held while coding.
    {
      kind: "footage", id: "held",
      captions: [{ text: "Deep in code, a casual Slack message *waits*." }],
      clips: [{
        file: "01_hold_vscode.mov", shot: "S3",
        needs: "Type in VS Code at Focus .7+; Sam: \"anyone want to grab lunch at 1?\" appears and is gone in about a second",
        in: 12.0, duration: 5.0,
        camera: [
          { t: 12.0, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 14.5, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 15.1, x: 0.86, y: 0.1, zoom: 2.2 },
        ],
        highlights: [
          { from: 15.1, to: 16.1, kind: "box", ...BANNER },
          { from: 16.3, to: 17.0, kind: "ring", ...MENU_ITEM, r: 0.03 },
        ],
        redactions: [],
      }],
    },
    // 10.0 to 16.0: contrast, part 2. On a break it flows. The wait for "Free" is cut and labeled.
    {
      kind: "footage", id: "flows",
      captions: [{ text: "On a break, the same kind of message *comes right through*." }],
      clips: [
        {
          file: "02_flow_youtube.mov", shot: "S4a",
          needs: "Cmd-Tab from VS Code to Chrome, YouTube (Creative Commons video) starts playing",
          in: 0.5, duration: 1.5,
          camera: [{ t: 0.5, x: 0.5, y: 0.5, zoom: 1.0 }],
          redactions: [],
        },
        {
          file: "02_flow_youtube.mov", shot: "S4b",
          needs: "Menu bar reads Free; Sam: \"lunch at 1? going to the place on 5th\" appears and stays",
          in: 32.0, duration: 4.5, chip: "30 s later",
          camera: [
            { t: 32.0, x: 0.8, y: 0.1, zoom: 2.0 },
            { t: 33.2, x: 0.8, y: 0.1, zoom: 2.0 },
            { t: 33.8, x: 0.86, y: 0.12, zoom: 2.2 },
          ],
          highlights: [
            { from: 32.2, to: 33.3, kind: "ring", ...MENU_ITEM, r: 0.03 },
            { from: 33.8, to: 36.5, kind: "box", ...BANNER },
          ],
          redactions: [],
        },
      ],
    },
    // 16.0 to 21.0: what matters gets through.
    {
      kind: "footage", id: "vip",
      captions: [{ text: "People you pick *always get through*. So do 2FA codes and calls." }],
      clips: [{
        file: "03_vip_shows.mov", shot: "S5",
        needs: "VS Code at Focus .7+; VIP Jordan: \"Can you hop on a call in 5?\" appears and stays",
        in: 10.0, duration: 5.0,
        camera: [
          { t: 10.0, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 11.2, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 11.8, x: 0.86, y: 0.12, zoom: 2.2 },
        ],
        highlights: [{ from: 11.8, to: 15.0, kind: "box", ...BANNER }],
        redactions: [],
      }],
    },
    // 21.0 to 26.0: the digest.
    {
      kind: "footage", id: "digest",
      captions: [{ text: "Everything that waited is in your *digest*, grouped and ranked." }],
      clips: [{
        file: "04_digest.mov", shot: "S6",
        needs: "Open the Digest from the menu bar panel, scroll slowly over the held test messages",
        in: 2.0, duration: 5.0,
        camera: [{ t: 2.0, x: 0.5, y: 0.45, zoom: 1.15 }, { t: 7.0, x: 0.5, y: 0.42, zoom: 1.35 }],
        redactions: [],
      }],
    },
    // 26.0 to 30.0: how it works, over the real Why? breakdown.
    {
      kind: "footage", id: "how",
      captions: [
        { text: "It reads what you're doing, rates each notification, and holds what can wait.", from: 0, to: 2.2 },
        { text: "Runs on your Mac with a *local model*.", from: 2.2 },
      ],
      clips: [{
        file: "05_why_panel.mov", shot: "S7",
        needs: "Click the Atha tray icon, click Why?, hold still 3 s on the signal breakdown",
        in: 1.0, duration: 4.0,
        camera: [{ t: 1.0, x: 0.8, y: 0.2, zoom: 1.8 }, { t: 2.2, x: 0.82, y: 0.32, zoom: 1.9 }],
        highlights: [
          { from: 1.1, to: 1.6, kind: "click", ...MENU_ITEM, r: 0.02 },
          { from: 2.0, to: 2.5, kind: "click", x: 0.8, y: 0.25, r: 0.02 },
        ],
        redactions: [],
      }],
    },
    // 30.0 to 33.0: proof card. Only numbers that can be backed up.
    {
      kind: "stats", id: "stats", duration: 3.0,
      kicker: "Built from",
      stats: [
        { value: "125", label: "students surveyed" },
        { value: "45", label: "interviews" },
      ],
    },
    // 33.0 to 36.0: close, then land on the hook's first frame so the loop is seamless.
    {
      kind: "close", id: "close", duration: 3.0,
      title: "Atha",
      tagline: "Notifications that wait for the right moment.",
      detail: "For macOS 14 and later",
      link: "github.com/Rhea-Shah23/atha-mac",
      handle: "@rheatshah",
      loopTo: "hook",
    },
  ],
};
