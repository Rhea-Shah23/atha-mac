// Synthesizes the whole soundtrack from the story timeline (no samples, nothing to license), then
// normalizes it to about -14 LUFS with ffmpeg's two-pass loudnorm. Output: public/audio/soundtrack.wav.
// Run: node scripts/make-audio.ts
import { execFileSync, spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { T, TOTAL, soundCues } from "../src/story.ts";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SR = 48000;
const N = Math.round(TOTAL * SR);
const L = new Float32Array(N);
const Rch = new Float32Array(N);

// Deterministic noise so every render sounds the same.
let seed = 1234567;
const rnd = () => ((seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff) * 2 - 1;

function add(t0: number, len: number, gain: number, pan: number, fn: (i: number, t: number) => number) {
  const s0 = Math.round(t0 * SR);
  const n = Math.round(len * SR);
  const gl = gain * Math.cos(((pan + 1) * Math.PI) / 4);
  const gr = gain * Math.sin(((pan + 1) * Math.PI) / 4);
  for (let i = 0; i < n; i++) {
    const j = s0 + i;
    if (j < 0 || j >= N) continue;
    const v = fn(i, i / SR);
    L[j] += v * gl;
    Rch[j] += v * gr;
  }
}

const env = (t: number, attack: number, decay: number) => (t < attack ? t / attack : Math.exp(-(t - attack) / decay));
const sine = (f: number, t: number) => Math.sin(2 * Math.PI * f * t);

/** RBJ band-pass, coefficients updated as the center frequency moves. */
function bandpass(len: number, f0: (t: number) => number, q: number, src: (t: number) => number): Float32Array {
  const out = new Float32Array(Math.round(len * SR));
  let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
  let b0 = 0, b2 = 0, a1 = 0, a2 = 0, a0 = 1;
  for (let i = 0; i < out.length; i++) {
    const t = i / SR;
    if (i % 32 === 0) {
      const w = (2 * Math.PI * f0(t)) / SR;
      const alpha = Math.sin(w) / (2 * q);
      b0 = alpha; b2 = -alpha; a0 = 1 + alpha; a1 = -2 * Math.cos(w); a2 = 1 - alpha;
    }
    const x = src(t);
    const y = (b0 * x + b2 * x2 - a1 * y1 - a2 * y2) / a0;
    x2 = x1; x1 = x; y2 = y1; y1 = y;
    out[i] = y;
  }
  return out;
}

const voices = {
  /** A soft mechanical key: a filtered noise tick with a little body. */
  key(t0: number) {
    const g = 0.05 + 0.03 * Math.abs(rnd());
    const buf = bandpass(0.03, () => 3200 + 900 * rnd(), 1.4, (t) => rnd() * env(t, 0.0005, 0.006));
    add(t0, 0.03, g * 2.2, rnd() * 0.25, (i, t) => buf[i] + 0.35 * sine(190, t) * env(t, 0.001, 0.008));
  },
  /** A banner landing: a gentle rising blip. */
  arrive(t0: number) {
    add(t0, 0.18, 0.11, 0.35, (_i, t) => sine(620 + 500 * Math.min(1, t / 0.05), t) * env(t, 0.004, 0.05));
  },
  /** Held: a crisp tick, a step higher for each banner the counter swallows. */
  tick(t0: number, v = 0) {
    const f = 1250 * Math.pow(2, (v * 2) / 12);
    add(t0, 0.12, 0.26, 0.5, (_i, t) => (sine(f, t) + 0.4 * sine(f * 2.01, t)) * env(t, 0.001, 0.028) + 0.4 * rnd() * env(t, 0.0003, 0.002));
  },
  /** Without Atha: a brighter, more insistent notification pop. */
  pop(t0: number) {
    add(t0, 0.3, 0.2, 0.4 - 0.15 * rnd(), (_i, t) => (sine(880, t) + 0.6 * sine(1320, t)) * env(t, 0.002, 0.09));
  },
  /** The contrast cut: a low thud. */
  thud(t0: number) {
    let phase = 0;
    const noise = bandpass(0.5, () => 160, 0.8, (t) => rnd() * env(t, 0.001, 0.05));
    add(t0, 0.7, 0.9, 0, (i, t) => {
      phase += (2 * Math.PI * (42 + 110 * Math.exp(-t / 0.07))) / SR;
      return Math.sin(phase) * env(t, 0.002, 0.2) + 0.6 * (noise[i] ?? 0);
    });
  },
  /** The urgent message: a clear two-note bell. */
  chime(t0: number) {
    const bell = (f: number) => (_i: number, t: number) =>
      sine(f, t) * env(t, 0.003, 0.9) + 0.45 * sine(f * 2.0, t) * env(t, 0.003, 0.55) +
      0.3 * sine(f * 2.76, t) * env(t, 0.002, 0.35) + 0.12 * sine(f * 5.4, t) * env(t, 0.001, 0.15);
    add(t0, 2.2, 0.2, -0.1, bell(1046.5));
    add(t0 + 0.13, 2.2, 0.17, 0.1, bell(1318.5));
  },
  /** Camera moves: a band-passed noise sweep. v=1 is the bigger version. */
  whoosh(t0: number, v = 0) {
    const len = v ? 0.55 : 0.38;
    const buf = bandpass(len, (t) => 350 + (v ? 2600 : 1600) * Math.sin((Math.PI * t) / len), 1.1, () => rnd());
    add(t0 - len * 0.35, len, v ? 0.22 : 0.12, -0.2, (i, t) => buf[i] * Math.pow(Math.sin((Math.PI * t) / len), 2));
  },
  /** Mouse click. */
  click(t0: number) {
    add(t0, 0.05, 0.22, 0.2, (_i, t) => 0.8 * rnd() * env(t, 0.0002, 0.0018) + sine(2100, t) * env(t, 0.0005, 0.008));
  },
  /** End card: a soft major-seventh swell that has faded out before the loop point. */
  rise(t0: number) {
    const notes = [261.6, 329.6, 392.0, 493.9];
    const len = TOTAL - t0 - 0.05;
    for (const [k, f] of notes.entries()) {
      add(t0 + k * 0.05, len, 0.045, (k - 1.5) * 0.3, (_i, t) => {
        const a = Math.min(1, t / 0.35) * Math.max(0, 1 - Math.max(0, t - (len - 1.6)) / 1.5);
        return (sine(f, t) + 0.25 * sine(f * 2, t)) * a;
      });
    }
  },
};

// A low, quiet pad under the focused scenes. It cuts out for the contrast and returns after.
const padGain = (t: number) => {
  if (t >= T.contrastStart && t < T.contrastEnd) return 0;
  const fadeIn = t < 0.02 ? t / 0.02 : 1;
  const endFade = t > T.endStart ? Math.max(0, 1 - (t - T.endStart) / 0.6) : 1;
  return 0.016 * fadeIn * endFade;
};
for (let j = 0; j < N; j++) {
  const t = j / SR;
  const g = padGain(t);
  if (!g) continue;
  const lfo = 0.75 + 0.25 * Math.sin(2 * Math.PI * 0.11 * t);
  const v = g * lfo * (sine(65.41, t) + 0.6 * sine(98.0, t) + 0.35 * sine(130.81, t + 0.01));
  L[j] += v;
  Rch[j] += v;
}

for (const c of soundCues()) {
  const fn = voices[c.kind] as (t0: number, v?: number) => void;
  fn(c.t, c.v);
}

// Write 16-bit stereo WAV.
function writeWav(file: string) {
  let peak = 0;
  for (let j = 0; j < N; j++) peak = Math.max(peak, Math.abs(L[j]), Math.abs(Rch[j]));
  const scale = peak > 0.98 ? 0.98 / peak : 1;
  const buf = Buffer.alloc(44 + N * 4);
  buf.write("RIFF", 0); buf.writeUInt32LE(36 + N * 4, 4); buf.write("WAVE", 8);
  buf.write("fmt ", 12); buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20); buf.writeUInt16LE(2, 22);
  buf.writeUInt32LE(SR, 24); buf.writeUInt32LE(SR * 4, 28); buf.writeUInt16LE(4, 32); buf.writeUInt16LE(16, 34);
  buf.write("data", 36); buf.writeUInt32LE(N * 4, 40);
  for (let j = 0; j < N; j++) {
    buf.writeInt16LE(Math.round(Math.max(-1, Math.min(1, L[j] * scale)) * 32767), 44 + j * 4);
    buf.writeInt16LE(Math.round(Math.max(-1, Math.min(1, Rch[j] * scale)) * 32767), 46 + j * 4);
  }
  fs.writeFileSync(file, buf);
}

const outDir = path.join(root, "public", "audio");
fs.mkdirSync(outDir, { recursive: true });
const raw = path.join(outDir, "soundtrack.raw.wav");
const final = path.join(outDir, "soundtrack.wav");
writeWav(raw);

// Two-pass loudness normalization to -14 LUFS integrated, true peak at most -1.5 dBTP.
const ffmpeg = path.join(root, "node_modules", ".bin", "remotion");
const target = "I=-13.4:TP=-1.5:LRA=11"; // lands at about -14 LUFS after AAC encoding
const pass1 = spawnSync(ffmpeg, ["ffmpeg", "-hide_banner", "-i", raw, "-af", `loudnorm=${target}:print_format=json`, "-f", "null", "-"], { encoding: "utf8" });
const err = pass1.stderr ?? "";
const m = JSON.parse(err.slice(err.lastIndexOf("{"), err.lastIndexOf("}") + 1)) as Record<string, string>;
execFileSync(ffmpeg, [
  "ffmpeg", "-hide_banner", "-y", "-i", raw, "-af",
  `loudnorm=${target}:measured_I=${m.input_i}:measured_TP=${m.input_tp}:measured_LRA=${m.input_lra}:measured_thresh=${m.input_thresh}:offset=${m.target_offset}:linear=true`,
  "-ar", String(SR), "-ac", "2", "-c:a", "pcm_s16le", final,
], { stdio: ["ignore", "ignore", "pipe"] });
fs.rmSync(raw);
console.log(`make-audio: ${soundCues().length} cues, measured ${m.input_i} LUFS before normalizing -> public/audio/soundtrack.wav`);
