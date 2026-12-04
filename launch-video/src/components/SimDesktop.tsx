import React from "react";
import { interpolate, spring, useCurrentFrame, useVideoConfig } from "remotion";
import type { SimBanner, SimClip } from "../types";
import { fontFamily, mono } from "../theme";

// A simulated Mac screen in points (a 1440x900 MacBook display). It only acts out what Atha really does:
// a held banner is visible for about a second and then removed, a shown banner stays, and the menu bar
// text uses the app's own format ("Focus .8 · 1"). Generic window chrome, no third-party logos.

export const SIM_SIZE = { width: 1440, height: 900 };
/** Where things are, as fractions of the screen, for camera keys and highlights in the config. */
export const SIM_POS = {
  menuItem: { x: 0.82, y: 0.0156, w: 0.084, h: 0.027 },
  banner: { x: 0.8694, y: 0.0811, w: 0.2389, h: 0.0822 },
};

const MENU_H = 28;
const BANNER = { x: 1080, y: 36, w: 344, h: 74 };
const WIN = { x: 40, y: 46, w: 1360, h: 830 };

function at<T extends { at: number }>(list: T[], t: number): T {
  return [...list].sort((a, b) => a.at - b.at).filter((e) => e.at <= t).pop() ?? list[0];
}

export const SimDesktop: React.FC<{ clip: SimClip }> = ({ clip }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;
  const front = at(clip.sim.front, t).app;
  const menu = at(clip.sim.menu, t).text;
  return (
    <div style={{ position: "absolute", inset: 0, width: SIM_SIZE.width, height: SIM_SIZE.height, overflow: "hidden", fontFamily }}>
      <div style={{ position: "absolute", inset: 0, background: "radial-gradient(120% 90% at 20% 10%, #2A2D4A 0%, #14152A 45%, #0B0B14 100%)" }} />
      {front === "editor" ? <Editor t={t} typing={clip.sim.typing} /> : <Browser t={t} />}
      <MenuBar app={front === "editor" ? "Code" : "Chrome"} atha={menu} />
      {(clip.sim.banners ?? []).map((b, i) => <Banner key={i} b={b} t={t} fps={fps} />)}
    </div>
  );
};

// MARK: menu bar

const MenuBar: React.FC<{ app: string; atha: string }> = ({ app, atha }) => {
  const holding = /·\s*\d+/.test(atha);
  return (
    <div
      style={{
        position: "absolute", left: 0, top: 0, width: SIM_SIZE.width, height: MENU_H, display: "flex", alignItems: "center",
        backgroundColor: "rgba(22,22,32,0.86)", color: "#F2F2F7", fontSize: 13.5, fontWeight: 500, padding: "0 14px",
        boxSizing: "border-box", gap: 20,
      }}
    >
      <span style={{ fontWeight: 700 }}>{app}</span>
      {["File", "Edit", "View", "Window", "Help"].map((m) => <span key={m}>{m}</span>)}
      <div style={{ position: "absolute", right: 205, top: 0, height: MENU_H, display: "flex", alignItems: "center", gap: 6 }}>
        <TrayIcon full={holding} />
        <span style={{ fontVariantNumeric: "tabular-nums", fontWeight: 600 }}>{atha}</span>
      </div>
      <div style={{ position: "absolute", right: 14, top: 0, height: MENU_H, display: "flex", alignItems: "center", gap: 18 }}>
        <WifiIcon />
        <BatteryIcon />
        <span>Thu 2:14 PM</span>
      </div>
    </div>
  );
};

/** Atha's tray: filled when Active, with lines when it is holding notifications. */
const TrayIcon: React.FC<{ full: boolean }> = ({ full }) => (
  <svg width="19" height="15" viewBox="0 0 19 15">
    <path d="M3 1.5h13l2.5 7v5H.5v-5z" fill="#F2F2F7" />
    <path d="M.5 8.5h5.5a3.5 3 0 0 0 7 0h5.5" fill="none" stroke="#16161F" strokeWidth="1.4" />
    {full ? <><rect x="5" y="3.4" width="9" height="1.3" rx=".6" fill="#16161F" /><rect x="5" y="5.6" width="9" height="1.3" rx=".6" fill="#16161F" /></> : null}
  </svg>
);

const WifiIcon: React.FC = () => (
  <svg width="17" height="13" viewBox="0 0 17 13" fill="none" stroke="#F2F2F7" strokeWidth="1.8" strokeLinecap="round">
    <path d="M1.5 4.5a10 10 0 0 1 14 0" /><path d="M4 7.3a6.3 6.3 0 0 1 9 0" /><circle cx="8.5" cy="10.6" r="1.2" fill="#F2F2F7" stroke="none" />
  </svg>
);

const BatteryIcon: React.FC = () => (
  <svg width="26" height="13" viewBox="0 0 26 13">
    <rect x=".7" y=".7" width="21.6" height="11.6" rx="3" fill="none" stroke="#F2F2F7" strokeOpacity=".55" strokeWidth="1.2" />
    <rect x="2.4" y="2.4" width="14" height="8.2" rx="1.6" fill="#F2F2F7" />
    <rect x="23.4" y="4.3" width="1.8" height="4.4" rx=".9" fill="#F2F2F7" fillOpacity=".55" />
  </svg>
);

// MARK: windows

const Window: React.FC<{ title: string; children: React.ReactNode; toolbar?: React.ReactNode }> = ({ title, children, toolbar }) => (
  <div
    style={{
      position: "absolute", left: WIN.x, top: WIN.y, width: WIN.w, height: WIN.h, borderRadius: 12, overflow: "hidden",
      backgroundColor: "#1E1E1E", boxShadow: "0 24px 70px rgba(0,0,0,0.55), 0 0 0 1px rgba(255,255,255,0.08)",
      display: "flex", flexDirection: "column",
    }}
  >
    <div style={{ height: 34, flexShrink: 0, backgroundColor: "#2A2A2E", display: "flex", alignItems: "center", padding: "0 14px", gap: 8, position: "relative" }}>
      {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => <span key={c} style={{ width: 12, height: 12, borderRadius: 6, backgroundColor: c }} />)}
      <span style={{ position: "absolute", left: 0, right: 0, textAlign: "center", color: "#B9B9C3", fontSize: 13, fontWeight: 500 }}>{title}</span>
    </div>
    {toolbar}
    <div style={{ flex: 1, position: "relative" }}>{children}</div>
  </div>
);

// The code on screen is from this repo (Sources/AthaCore/Focus/Thresholds.swift).
const CODE = [
  "/// The band for a state and score. With no estimate yet, the middle band is used.",
  "public func band(state: FocusState?, score: Double?) -> Band {",
  "    switch state {",
  "    case .meetingOrPresenting: return .meeting",
  "    case .leisure, .idle: return .leisure",
  "    default:",
  "        guard let score else { return .mid }",
  "        if score < lowScoreBelow { return .low }",
  "        if score > highScoreAbove { return .high }",
  "        return .mid",
  "    }",
  "}",
  "",
  "public func threshold(state: FocusState?, score: Double?) -> (value: Int, band: Band) {",
  "    let b = band(state: state, score: score)",
];
const TYPED = "    return (value(for: b), b)";
const FILES = ["Categorizer.swift", "FocusEngine.swift", "FocusModels.swift", "FocusScoring.swift", "Thresholds.swift"];

const Editor: React.FC<{ t: number; typing?: { from: number; cps: number } }> = ({ t, typing }) => {
  const typed = typing ? TYPED.slice(0, Math.max(0, Math.floor((t - typing.from) * typing.cps))) : "";
  const lines = [...CODE, typed];
  const caretOn = Math.floor(t * 2) % 2 === 0 || (typing && t > typing.from && typed.length < TYPED.length);
  return (
    <Window title="Thresholds.swift · atha-mac">
      <div style={{ position: "absolute", inset: 0, display: "flex" }}>
        <div style={{ width: 210, backgroundColor: "#181818", borderRight: "1px solid #2B2B2B", padding: "14px 0", color: "#C5C5CC", fontSize: 13 }}>
          <div style={{ padding: "0 16px 8px", fontSize: 11, fontWeight: 700, letterSpacing: 1, color: "#8B8B95" }}>ATHA-MAC</div>
          <div style={{ padding: "3px 16px" }}>Sources / AthaCore / Focus</div>
          {FILES.map((f) => (
            <div key={f} style={{ padding: "3px 16px 3px 36px", backgroundColor: f === "Thresholds.swift" ? "#37373D" : undefined, color: f === "Thresholds.swift" ? "#FFFFFF" : undefined }}>{f}</div>
          ))}
        </div>
        <div style={{ flex: 1, padding: "18px 0", fontFamily: mono, fontSize: 19, lineHeight: "30px", color: "#D4D4D4", overflow: "hidden" }}>
          {lines.map((line, i) => (
            <div key={i} style={{ display: "flex", whiteSpace: "pre" }}>
              <span style={{ width: 56, textAlign: "right", paddingRight: 22, color: i === lines.length - 1 ? "#C6C6C6" : "#6E7681" }}>{i + 24}</span>
              <span><Swift line={line} />{i === lines.length - 1 && caretOn ? <span style={{ display: "inline-block", width: 2, height: 23, verticalAlign: "-5px", backgroundColor: "#AEAFAD" }} /> : null}</span>
            </div>
          ))}
        </div>
        <Minimap lines={lines} />
      </div>
    </Window>
  );
};

/** The editor's overview strip on the right: one thin bar per line. */
const Minimap: React.FC<{ lines: string[] }> = ({ lines }) => (
  <div style={{ width: 110, borderLeft: "1px solid #2B2B2B", padding: "18px 10px", display: "flex", flexDirection: "column", gap: 4 }}>
    {[...lines, ...lines.slice(0, 12)].map((l, i) => {
      const indent = l.length - l.trimStart().length;
      return <div key={i} style={{ height: 3, marginLeft: indent * 1.6, width: Math.min(84, l.trim().length * 0.9), backgroundColor: l.trim().startsWith("//") ? "#4E7A40" : "#6B6B78", opacity: 0.8 }} />;
    })}
  </div>
);

const KEYWORDS = new Set(["public", "func", "switch", "case", "return", "default", "guard", "let", "else", "if", "var"]);

/** Just enough Swift highlighting to look like an editor. */
const Swift: React.FC<{ line: string }> = ({ line }) => {
  if (line.trim().startsWith("//")) return <span style={{ color: "#6A9955" }}>{line}</span>;
  return (
    <>
      {line.split(/(\b\w+\b)/g).map((tok, i) => {
        const color = KEYWORDS.has(tok) ? "#C586C0" : /^[A-Z]/.test(tok) ? "#4EC9B0" : /^\d+$/.test(tok) ? "#B5CEA8" : undefined;
        return <span key={i} style={color ? { color } : undefined}>{tok}</span>;
      })}
    </>
  );
};

const Browser: React.FC<{ t: number }> = ({ t }) => {
  const toolbar = (
    <div style={{ height: 40, flexShrink: 0, backgroundColor: "#2A2A2E", borderTop: "1px solid #333", display: "flex", alignItems: "center", padding: "0 16px", gap: 14 }}>
      <span style={{ color: "#8B8B95", fontSize: 16 }}>‹ ›</span>
      <div style={{ flex: 1, height: 28, borderRadius: 14, backgroundColor: "#1B1B1F", color: "#D8D8DE", fontSize: 13.5, display: "flex", alignItems: "center", padding: "0 14px" }}>
        youtube.com/watch
      </div>
    </div>
  );
  const progress = 0.34 + t * 0.004;
  const drift = t * 18;
  return (
    <Window title="Mountain timelapse, 4K" toolbar={toolbar}>
      <div style={{ position: "absolute", inset: 0, backgroundColor: "#0F0F0F", display: "flex", flexDirection: "column", alignItems: "center", paddingTop: 22 }}>
        <div style={{ width: 1040, height: 585, borderRadius: 14, overflow: "hidden", position: "relative", backgroundColor: "#000" }}>
          {/* A stand-in for a video: a slow, drifting dusk landscape. */}
          <div style={{ position: "absolute", inset: 0, background: "linear-gradient(180deg, #F5A86B 0%, #D9687A 38%, #5B4A8B 70%, #1E2346 100%)" }} />
          <div style={{ position: "absolute", left: -200 + drift, bottom: 0, width: 1600, height: 300, background: "linear-gradient(160deg, transparent 30%, #2B2A4F 30.5%)", opacity: 0.9 }} />
          <div style={{ position: "absolute", left: -400 + drift * 1.8, bottom: 0, width: 1800, height: 200, background: "linear-gradient(200deg, transparent 35%, #15172E 35.5%)" }} />
          <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 5, backgroundColor: "rgba(255,255,255,0.25)" }}>
            <div style={{ width: `${progress * 100}%`, height: "100%", backgroundColor: "#FF3B30" }} />
          </div>
        </div>
        <div style={{ width: 1040, marginTop: 16, color: "#F1F1F1", fontSize: 20, fontWeight: 700 }}>Mountain timelapse, 4K</div>
        <div style={{ width: 1040, marginTop: 6, color: "#9A9AA3", fontSize: 14 }}>Nature Channel · 2.1M views</div>
      </div>
    </Window>
  );
};

// MARK: banner

const Banner: React.FC<{ b: SimBanner; t: number; fps: number }> = ({ b, t, fps }) => {
  if (t < b.at) return null;
  const inP = spring({ frame: Math.round((t - b.at) * fps), fps, config: { damping: 18, stiffness: 180 }, durationInFrames: 12 });
  const outStart = b.heldAfter !== undefined ? b.at + b.heldAfter : Infinity;
  const outP = t < outStart ? 0 : interpolate(t - outStart, [0, 0.28], [0, 1], { extrapolateRight: "clamp" });
  if (outP >= 1) return null;
  const x = interpolate(inP, [0, 1], [BANNER.w + 40, 0]) + outP * (BANNER.w + 40);
  return (
    <div
      style={{
        position: "absolute", left: BANNER.x, top: BANNER.y, width: BANNER.w, height: BANNER.h, boxSizing: "border-box",
        transform: `translateX(${x}px)`, opacity: 1 - outP * 0.6,
        borderRadius: 18, backgroundColor: "rgba(48,48,58,0.94)", boxShadow: "0 10px 30px rgba(0,0,0,0.45), 0 0 0 0.5px rgba(255,255,255,0.18)",
        display: "flex", alignItems: "center", gap: 11, padding: "0 14px", color: "#FFFFFF",
      }}
    >
      <ChatIcon />
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ display: "flex", justifyContent: "space-between", fontSize: 13.5, fontWeight: 700 }}>
          <span>{b.sender}</span>
          <span style={{ fontWeight: 400, fontSize: 12, color: "#B4B4BE" }}>now</span>
        </div>
        <div style={{ fontSize: 13.5, color: "#E6E6EC", marginTop: 2, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{b.body}</div>
        <div style={{ fontSize: 11.5, color: "#A0A0AA", marginTop: 2 }}>{b.app}</div>
      </div>
    </div>
  );
};

/** A generic chat-app icon (not any company's logo). */
const ChatIcon: React.FC = () => (
  <svg width="38" height="38" viewBox="0 0 38 38">
    <rect width="38" height="38" rx="9" fill="#5B3A7A" />
    <path d="M10 12.5a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3h-7l-5 4v-4h0a3 3 0 0 1-3-3z" fill="#FFFFFF" />
  </svg>
);
