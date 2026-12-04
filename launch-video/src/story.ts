// The whole story as data: every message, decision, camera move, caption and sound cue, in seconds.
// No imports, so both the Remotion components and scripts/make-audio.ts (plain Node) read the same timeline.
//
// What the app really does, and how each beat maps to it (see NOTES.md for the details):
// - A held banner is on screen while the local model decides (about a second), then Atha closes it.
// - The menu bar shows the state, score and held count in the app's own format: "Focus .8 · 6".
// - In deep focus (score above .7) a banner needs importance 8+ to show; on a break, 3+.
// - The state only changes after it has held for 20 s, so the switch to a break is cut and labeled.
// - The digest notification and window use the app's real strings.

export const FPS = 30;
export const TOTAL = 38;

export type FormatId = "16x9" | "9x16";

export type Msg = {
  id: string;
  app: "Chat" | "Mail" | "Atha";
  title: string;
  subtitle: string;
  body: string;
  /** Seconds: when the banner lands. */
  at: number;
  /** held: Atha closes it at `decided`. through: Atha lets it through ("Let through" tag at `decided`).
   *  shown: shown normally, no decision worth marking (on a break). */
  outcome: "held" | "through" | "shown";
  decided?: number;
  /** When it leaves the screen if it was not held (clicked, or macOS dismissed it). */
  gone?: number;
};

const jess = (id: string, at: number, body: string): Msg => ({
  id, app: "Chat", title: "Jess", subtitle: "Chat", body, at, outcome: "held", decided: at + 0.85,
});

/** The six held messages. Spaced 1.2 s apart: macOS only shows the newest banner when one app sends faster
 *  than about one per second, so a faster burst would not be what Atha actually sees. */
export const HELD: Msg[] = [
  jess("m1", 0.15, "hey"),
  jess("m2", 2.3, "lol look at this"),
  jess("m3", 3.5, "are you free"),
  jess("m4", 4.7, "?"),
  jess("m5", 5.9, "dinner??"),
  jess("m6", 7.1, "PING"),
];
/** After the decision a "Held" tag shows for FLIGHT_DELAY, then the banner shrinks into the menu bar counter.
 *  Banner on screen to gone: about 1 s, like the real app. */
export const FLIGHT_DELAY = 0.12;
export const FLIGHT = 0.42;
export const flightStart = (m: Msg) => (m.decided ?? m.at) + FLIGHT_DELAY;
export const landsAt = (m: Msg) => flightStart(m) + FLIGHT;

export const T = {
  testsPass: 8.35,
  contrastStart: 9.0,
  contrastEnd: 13.8,
  urgentAt: 14.45,
  urgentDecided: 15.3,
  cursorShow: 15.85,
  urgentClick: 17.25,
  switcherAt: 18.45,
  browserAt: 19.15,
  timeJump: 20.9,
  tacosAt: 22.1,
  tacosGone: 25.0,
  clockFlip: 25.45,
  digestBannerAt: 25.5,
  digestClick: 26.75,
  digestOpen: 26.95,
  endStart: 34.0,
};

export const URGENT: Msg = {
  id: "urgent", app: "Mail", title: "Prof. Chen", subtitle: "CS 161 · Exam update", body: "Exam moved to 2 PM today.",
  at: T.urgentAt, outcome: "through", decided: T.urgentDecided, gone: T.urgentClick + 0.15,
};
export const TACOS: Msg = {
  id: "tacos", app: "Chat", title: "Jess", subtitle: "Chat", body: "ok tacos at 7?", at: T.tacosAt, outcome: "shown", gone: T.tacosGone,
};
/** Atha's own digest notification, with the text AppModel.deliverDigest builds. */
export const DIGEST_BANNER: Msg = {
  id: "digest", app: "Atha", title: "Atha digest: 6 held", subtitle: "Atha", body: "1 may need a decision. Chat (Jess)",
  at: T.digestBannerAt, outcome: "shown", gone: T.digestClick + 0.15,
};
/** The same six, landing with no Atha in the contrast cut. */
export const CONTRAST_STACK = HELD.map((m, i) => ({ ...m, at: T.contrastStart + 0.3 + i * 0.36 }));

// Code the student types. Python, short lines so it also fits the narrow 9:16 window.
export const CODE_BEFORE = [
  "import heapq",
  "from collections import defaultdict",
  "",
  "INF = float(\"inf\")",
  "",
  "",
  "class Graph:",
  "    def __init__(self):",
  "        self.edges = defaultdict(list)",
  "",
  "    def add_edge(self, u, v, w):",
  "        self.edges[u].append((v, w))",
  "        self.edges[v].append((u, w))",
  "",
  "    def shortest(self, start, goal):",
  "        dist = {start: 0}",
  "        prev = {}",
  "        queue = [(0, start)]",
];
export const CODE_TYPED = [
  "        while queue:",
  "            d, node = heapq.heappop(queue)",
  "            if node == goal:",
  "                break",
  "            if d > dist.get(node, INF):",
  "                continue",
  "            for nxt, w in self.edges[node]:",
  "                nd = d + w",
  "                if nd < dist.get(nxt, INF):",
  "                    dist[nxt] = nd",
  "                    prev[nxt] = node",
  "                    heapq.heappush(queue, (nd, nxt))",
  "        return walk(prev, goal), dist.get(goal)",
];
/** Typing runs from before frame 0 (so the first frame is mid-line) until the cursor leaves the editor. */
export const TYPING = { from: -1.4, until: T.cursorShow, cps: 17 };

/** Characters typed (indentation is inserted by the editor, not typed) at time t. */
export function typedChars(t: number): number {
  const end = Math.min(t, TYPING.until);
  return Math.max(0, Math.floor((end - TYPING.from) * TYPING.cps));
}

/** The times each typed character lands, for key-click sounds. */
export function keyTimes(): number[] {
  const total = CODE_TYPED.reduce((n, l) => n + l.trimStart().length, 0);
  const out: number[] = [];
  for (let i = 0; i < total; i++) {
    const t = TYPING.from + i / TYPING.cps;
    if (t >= 0 && t < TYPING.until) out.push(t);
  }
  return out;
}

export type Caption = { from: number; to: number; text: string };
/** Six words at most. The hook is on screen from frame 0, the end card carries its own text. */
export const CAPTIONS: Caption[] = [
  { from: 0, to: 2.1, text: "My Mac decides who interrupts me." },
  { from: 2.4, to: 5.6, text: "The noise gets held." },
  { from: 5.8, to: 9.0, text: "My code keeps moving." },
  { from: 9.0, to: 13.8, text: "Same pings. No Atha." },
  { from: 14.4, to: 18.4, text: "What matters still gets through." },
  { from: 19.15, to: 25.4, text: "On a break, messages flow." },
  { from: 27.3, to: 33.8, text: "6 held. 1 needed you." },
];

/** Camera: center (x, y) and visible width w, in desktop points (the desktop is 1440 x 900).
 *  A key either cuts or moves there over `dur` seconds with ease-out-expo. */
export type CamKey = { t: number; x: number; y: number; w: number; cut?: boolean; dur?: number };

export const CAMERA: Record<FormatId, CamKey[]> = {
  "16x9": [
    { t: 0, x: 1060, y: 214, w: 760, cut: true },
    { t: 0.95, x: 1190, y: 150, w: 600, dur: 0.5 },
    { t: 2.15, x: 1110, y: 190, w: 680, dur: 0.45 },
    { t: 3.1, x: 1195, y: 150, w: 610, dur: 0.4 },
    { t: 4.55, x: 1120, y: 190, w: 660, dur: 0.4 },
    { t: 5.5, x: 1195, y: 150, w: 600, dur: 0.4 },
    { t: 6.95, x: 1110, y: 200, w: 700, dur: 0.4 },
    { t: 8.05, x: 1030, y: 640, w: 820, dur: 0.45 },
    { t: 9.0, x: 1010, y: 262, w: 860, cut: true },
    { t: 11.3, x: 1150, y: 300, w: 700, dur: 2.2 },
    { t: 13.8, x: 1060, y: 214, w: 760, cut: true },
    { t: 14.25, x: 1190, y: 160, w: 600, dur: 0.4 },
    { t: 15.75, x: 1030, y: 250, w: 840, dur: 0.5 },
    { t: 17.35, x: 1060, y: 230, w: 800, dur: 0.6 },
    { t: 19.15, x: 900, y: 290, w: 1000, cut: true },
    { t: 20.7, x: 1215, y: 120, w: 560, dur: 0.4 },
    { t: 21.95, x: 1080, y: 230, w: 820, dur: 0.45 },
    { t: 23.6, x: 920, y: 300, w: 1040, dur: 1.4 },
    { t: 25.35, x: 1190, y: 150, w: 620, dur: 0.4 },
    { t: 26.2, x: 1080, y: 230, w: 800, dur: 0.4 },
    { t: 26.95, x: 910, y: 448, w: 1160, cut: true },
    { t: 28.0, x: 860, y: 300, w: 780, dur: 0.6 },
    { t: 30.3, x: 900, y: 560, w: 800, dur: 0.6 },
    { t: 32.3, x: 910, y: 448, w: 1160, dur: 0.6 },
  ],
  "9x16": [
    { t: 0, x: 1186, y: 426, w: 480, cut: true },
    { t: 0.95, x: 1245, y: 340, w: 380, dur: 0.5 },
    { t: 2.15, x: 1171, y: 400, w: 450, dur: 0.45 },
    { t: 3.1, x: 1245, y: 340, w: 385, dur: 0.4 },
    { t: 4.55, x: 1168, y: 400, w: 445, dur: 0.4 },
    { t: 5.5, x: 1245, y: 340, w: 380, dur: 0.4 },
    { t: 6.95, x: 1176, y: 410, w: 460, dur: 0.4 },
    { t: 8.05, x: 1186, y: 520, w: 480, dur: 0.45 },
    { t: 9.0, x: 1199, y: 450, w: 506, cut: true },
    { t: 11.3, x: 1225, y: 420, w: 420, dur: 2.2 },
    { t: 13.8, x: 1186, y: 426, w: 480, cut: true },
    { t: 14.25, x: 1240, y: 360, w: 400, dur: 0.4 },
    { t: 15.75, x: 1186, y: 426, w: 480, dur: 0.5 },
    { t: 17.35, x: 1186, y: 426, w: 480, dur: 0.6 },
    { t: 19.15, x: 1199, y: 450, w: 506, cut: true },
    { t: 20.7, x: 1245, y: 340, w: 380, dur: 0.4 },
    { t: 21.95, x: 1171, y: 400, w: 450, dur: 0.45 },
    { t: 23.6, x: 1199, y: 450, w: 506, dur: 1.4 },
    { t: 25.35, x: 1240, y: 360, w: 400, dur: 0.4 },
    { t: 26.2, x: 1186, y: 426, w: 480, dur: 0.4 },
    { t: 26.95, x: 1199, y: 450, w: 506, cut: true },
    { t: 28.0, x: 1166, y: 330, w: 440, dur: 0.6 },
    { t: 30.3, x: 1166, y: 560, w: 440, dur: 0.6 },
    { t: 32.3, x: 1199, y: 450, w: 506, dur: 0.6 },
  ],
};

/** The mouse pointer: where it is at each key (desktop points; null = hidden). Moves ease out. */
export type CursorKey = { t: number; x: number; y: number; dur?: number; click?: boolean };
export const CURSOR: Record<FormatId, { show: [number, number][]; keys: CursorKey[] }> = {
  "16x9": {
    show: [[T.cursorShow, T.switcherAt], [T.tacosGone - 0.6, T.digestOpen + 0.3]],
    keys: [
      { t: T.cursorShow, x: 760, y: 420 },
      { t: T.cursorShow + 0.25, x: 1238, y: 92, dur: 1.0 },
      { t: T.urgentClick, x: 1238, y: 92, click: true },
      { t: T.tacosGone - 0.6, x: 880, y: 420 },
      { t: T.digestBannerAt + 0.35, x: 1235, y: 98, dur: 0.85 },
      { t: T.digestClick, x: 1235, y: 98, click: true },
    ],
  },
  "9x16": {
    show: [[T.cursorShow, T.switcherAt], [T.tacosGone - 0.6, T.digestOpen + 0.3]],
    keys: [
      { t: T.cursorShow, x: 1090, y: 560 },
      { t: T.cursorShow + 0.25, x: 1250, y: 100, dur: 1.0 },
      { t: T.urgentClick, x: 1250, y: 100, click: true },
      { t: T.tacosGone - 0.6, x: 1150, y: 420 },
      { t: T.digestBannerAt + 0.35, x: 1245, y: 98, dur: 0.85 },
      { t: T.digestClick, x: 1245, y: 98, click: true },
    ],
  },
};

/** Held count at time t (the counter rolls when a banner lands in it). */
export function heldCount(t: number): number {
  return HELD.filter((m) => landsAt(m) <= t).length;
}

export type Cue = { t: number; kind: "key" | "arrive" | "tick" | "thud" | "pop" | "chime" | "whoosh" | "click" | "rise"; v?: number };

/** Every sound, derived from the timeline above. */
export function soundCues(): Cue[] {
  const cues: Cue[] = [];
  for (const t of keyTimes()) {
    if (t >= T.contrastStart + 0.5 && t < T.contrastEnd) continue; // typing stops while buried
    cues.push({ t, kind: "key" });
  }
  HELD.forEach((m, i) => {
    cues.push({ t: m.at, kind: "arrive" });
    cues.push({ t: landsAt(m), kind: "tick", v: i });
  });
  cues.push({ t: T.contrastStart, kind: "thud" });
  CONTRAST_STACK.forEach((m) => cues.push({ t: m.at, kind: "pop" }));
  cues.push({ t: T.contrastEnd - 0.12, kind: "whoosh", v: 1 });
  cues.push({ t: T.urgentAt, kind: "chime" });
  cues.push({ t: T.urgentClick, kind: "click" });
  cues.push({ t: T.switcherAt, kind: "click" });
  cues.push({ t: T.tacosAt, kind: "arrive" });
  cues.push({ t: T.digestBannerAt, kind: "arrive" });
  cues.push({ t: T.digestClick, kind: "click" });
  cues.push({ t: T.endStart, kind: "rise" });
  // Whooshes on the bigger camera moves (not on every small push).
  for (const k of CAMERA["16x9"]) {
    if (!k.cut && (k.dur ?? 0.5) >= 0.45 && k.t > 0.5) cues.push({ t: k.t, kind: "whoosh", v: 0 });
  }
  cues.push({ t: T.browserAt, kind: "whoosh", v: 1 });
  cues.push({ t: T.digestOpen, kind: "whoosh", v: 1 });
  return cues.sort((a, b) => a.t - b.t);
}
