import { SIM_POS } from "./components/SimDesktop";
import type { VideoConfig } from "./types";

// Everything you see and when you see it lives here: copy, timing, camera, highlights and blur boxes.
// Components only read this file.
//
// Three kinds of clip:
//   sim:     the animated Mac desktop (components/SimDesktop.tsx). It acts out only what Atha does: a held
//            banner is on screen for about a second and then removed, a shown banner stays, the menu bar
//            uses the app's own text ("Focus .8 · 1"). Labeled "Simulated" on screen.
//   still:   a window Atha rendered itself from made-up demo data (docs/assets). Labeled as such.
//   footage: a real screen recording in footage/ (see PLAN.md). Swap any clip to this kind once you have one;
//            its times are then seconds of the raw recording.
// Times in sim and still clips are seconds from the clip start; positions are fractions of the content.

const BANNER = SIM_POS.banner; // a banner on the simulated screen, top right
const MENU_ITEM = SIM_POS.menuItem; // Atha's menu bar text
const EDITOR_FOCUSED = { front: [{ at: 0, app: "editor" as const }], typing: { from: 0, cps: 9 } };

export const config: VideoConfig = {
  fps: 30,
  colors: {
    background: "#0A0A10",
    text: "#FFFFFF",
    muted: "#A9ACC8",
    accent: "#8C8FFF", // the logo's indigo, lifted for contrast on near-black
    panel: "#16161F",
  },
  chips: { realFootage: "Real screen recording", still: "Atha's own window · demo data", simulated: "Simulated", showSpeed: true },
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
      captionArea: { x: 140, y: 700, w: 1640, h: 320 }, captionMode: "overlay",
      captionSize: 66, headlineSize: 90, chipSize: 30, cardScale: 1,
    },
    {
      id: "1x1", composition: "Launch-1x1", width: 1080, height: 1080,
      viewport: { x: 0, y: 0, w: 1080, h: 770 },
      captionArea: { x: 64, y: 770, w: 952, h: 310 }, captionMode: "band",
      captionSize: 46, headlineSize: 68, chipSize: 26, cardScale: 0.8,
    },
  ],

  scenes: [
    // 0.0 to 2.0: the hook. A Slack banner lands over the editor and Atha removes it about a second later.
    {
      kind: "screen", id: "hook",
      headline: "My Mac can tell when I'm focused.",
      clips: [{
        kind: "sim", shot: "S1", duration: 2.0,
        sim: {
          ...EDITOR_FOCUSED,
          menu: [{ at: 0, text: "Focus .8" }, { at: 1.6, text: "Focus .8 · 1" }],
          banners: [{ at: 0.3, app: "Slack", sender: "Sam Rivera", body: "anyone want to grab lunch at 1?", heldAfter: 1.0 }],
        },
        camera: [{ t: 0, x: 0.86, y: 0.2, zoom: 1.6 }],
        highlights: [{ from: 1.6, to: 2.0, kind: "box", ...MENU_ITEM }],
      }],
    },
    // 2.0 to 5.0: the problem.
    {
      kind: "screen", id: "problem",
      captions: [{ text: "Every ping pulls you out. Do\u00A0Not\u00A0Disturb also hides the ones that matter." }],
      clips: [{
        kind: "sim", shot: "S2", duration: 3.0,
        sim: { ...EDITOR_FOCUSED, menu: [{ at: 0, text: "Focus .8" }] },
        camera: [{ t: 0, x: 0.5, y: 0.5, zoom: 1.0 }, { t: 3.0, x: 0.45, y: 0.42, zoom: 1.25 }],
      }],
    },
    // 5.0 to 10.0: contrast, part 1. Held while coding.
    {
      kind: "screen", id: "held",
      captions: [{ text: "Deep in code, a casual Slack message *waits*." }],
      clips: [{
        kind: "sim", shot: "S3", duration: 5.0,
        sim: {
          ...EDITOR_FOCUSED,
          menu: [{ at: 0, text: "Focus .8" }, { at: 3.6, text: "Focus .8 · 1" }],
          banners: [{ at: 2.3, app: "Slack", sender: "Sam Rivera", body: "anyone want to grab lunch at 1?", heldAfter: 1.0 }],
        },
        camera: [
          { t: 0, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 2.0, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 2.5, x: 0.86, y: 0.12, zoom: 2.2 },
        ],
        highlights: [
          { from: 2.5, to: 3.3, kind: "box", ...BANNER },
          { from: 3.6, to: 5.0, kind: "box", ...MENU_ITEM },
        ],
      }],
    },
    // 10.0 to 16.0: contrast, part 2. On a break it shows. The 20 s Atha needs to call it a break is cut and labeled.
    {
      kind: "screen", id: "flows",
      captions: [{ text: "On a break, the same kind of message *comes right through*." }],
      clips: [
        {
          kind: "sim", shot: "S4a", duration: 1.5,
          sim: {
            front: [{ at: 0, app: "editor" }, { at: 0.5, app: "browser" }],
            menu: [{ at: 0, text: "Focus .8 · 1" }],
          },
          camera: [{ t: 0, x: 0.5, y: 0.5, zoom: 1.0 }],
        },
        {
          // About 30 s on the video: the state has switched to Free and the score has eased down to about .4.
          kind: "sim", shot: "S4b", duration: 4.5, chip: "30 s later",
          sim: {
            front: [{ at: 0, app: "browser" }],
            menu: [{ at: 0, text: "Free .4 · 1" }],
            banners: [{ at: 1.3, app: "Slack", sender: "Sam Rivera", body: "lunch at 1? going to the place on 5th" }],
          },
          camera: [
            { t: 0, x: 0.9, y: 0.1, zoom: 2.0 },
            { t: 1.3, x: 0.9, y: 0.1, zoom: 2.0 },
            { t: 1.8, x: 0.86, y: 0.12, zoom: 2.2 },
          ],
          highlights: [
            { from: 0.2, to: 1.2, kind: "box", ...MENU_ITEM },
            { from: 1.8, to: 4.5, kind: "box", ...BANNER },
          ],
        },
      ],
    },
    // 16.0 to 21.0: what matters gets through, even in deep focus.
    {
      kind: "screen", id: "vip",
      captions: [{ text: "People you pick *always get through*. So do 2FA codes and calls." }],
      clips: [{
        kind: "sim", shot: "S5", duration: 5.0,
        sim: {
          ...EDITOR_FOCUSED,
          menu: [{ at: 0, text: "Focus .8 · 1" }],
          banners: [{ at: 1.3, app: "Slack", sender: "Jordan Lee", body: "Can you hop on a call in 5?" }],
        },
        camera: [
          { t: 0, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 1.1, x: 0.5, y: 0.5, zoom: 1.0 },
          { t: 1.6, x: 0.86, y: 0.12, zoom: 2.2 },
        ],
        highlights: [{ from: 1.7, to: 5.0, kind: "box", ...BANNER }],
      }],
    },
    // 21.0 to 26.0: the digest, as Atha renders it.
    {
      kind: "screen", id: "digest",
      captions: [{ text: "Everything that waited is in your *digest*, grouped and ranked." }],
      clips: [{
        kind: "still", shot: "S6", duration: 5.0, image: "digest.png",
        camera: [
          { t: 0, x: 0.33, y: 0.26, zoom: 1.8 },
          { t: 2.2, x: 0.35, y: 0.28, zoom: 1.75 },
          { t: 2.9, x: 0.36, y: 0.55, zoom: 1.6 },
        ],
        highlights: [{ from: 3.1, to: 5.0, kind: "box", x: 0.358, y: 0.56, w: 0.55, h: 0.03 }],
      }],
    },
    // 26.0 to 30.0: how it works, over Atha's menu panel: the signals behind the score, then the local model.
    {
      kind: "screen", id: "how",
      captions: [
        { text: "It reads what you're doing, rates each notification, and holds what can wait.", from: 0, to: 2.2 },
        { text: "Runs on your Mac with a *local model*.", from: 2.2 },
      ],
      clips: [{
        kind: "still", shot: "S7", duration: 4.0, image: "menu-panel.png",
        camera: [
          { t: 0, x: 0.5, y: 0.35, zoom: 1.45 },
          { t: 1.9, x: 0.5, y: 0.36, zoom: 1.5 },
          { t: 2.4, x: 0.42, y: 0.86, zoom: 1.6 },
        ],
        highlights: [
          { from: 0.3, to: 2.0, kind: "box", x: 0.5, y: 0.392, w: 0.66, h: 0.205 },
          { from: 2.4, to: 4.0, kind: "box", x: 0.3, y: 0.882, w: 0.31, h: 0.03 },
        ],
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
