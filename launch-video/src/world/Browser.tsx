import React from "react";
import type { FormatId } from "../story";
import { C, LAYOUT, R, sans, shadow, tight } from "../theme";
import { Lights } from "./Desktop";

/** A generic browser: tab strip, address bar, and a video page with an abstract rally playing. No real brands. */
export const Browser: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  const r = LAYOUT[format].browser;
  const wide = format === "16x9";
  const playerW = r.w - (wide ? 300 : 28);
  const playerH = playerW * 9 / 16;
  return (
    <div
      style={{
        position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, borderRadius: R, overflow: "hidden",
        backgroundColor: C.window, boxShadow: `${shadow}, inset 0 0 0 1px ${C.line}`, fontFamily: sans, letterSpacing: tight, color: C.text,
      }}
    >
      <div style={{ height: 40, backgroundColor: C.chrome, display: "flex", alignItems: "flex-end", padding: "0 14px", gap: 8 }}>
        <div style={{ alignSelf: "center", marginRight: 10 }}><Lights /></div>
        {wide ? <Tab title="Lecture 12: Graphs" /> : null}
        <Tab title="Longest rally ever" active />
      </div>
      <div style={{ height: 42, backgroundColor: C.window, display: "flex", alignItems: "center", gap: 12, padding: "0 14px", borderBottom: `1px solid ${C.line}` }}>
        <svg width="34" height="14" viewBox="0 0 34 14" fill="none" stroke={C.muted} strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d="M7 2L2 7l5 5" /><path d="M27 2l5 5-5 5" /></svg>
        <div style={{ flex: 1, height: 28, borderRadius: R, backgroundColor: C.panel, display: "flex", alignItems: "center", padding: "0 12px", fontSize: 13.5, color: C.muted }}>
          watch.example/longest-rally
        </div>
      </div>
      <div style={{ padding: wide ? "20px 24px" : "14px", display: "flex", gap: 22 }}>
        <div style={{ width: playerW }}>
          <Rally t={t} w={playerW} h={playerH} />
          <div style={{ fontSize: wide ? 20 : 16, fontWeight: 700, marginTop: 14 }}>Longest rally ever (full point)</div>
          <div style={{ fontSize: 13.5, color: C.muted, marginTop: 4 }}>Rally Club · 1.2M views</div>
        </div>
        {wide ? (
          <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 14 }}>
            {["Top 10 serves", "Net play, explained", "Match point, slow motion"].map((title, i) => (
              <div key={title} style={{ display: "flex", flexDirection: "column", gap: 6 }}>
                <div style={{ height: 96, borderRadius: R, backgroundColor: ["#1E2A26", "#262230", "#2A241C"][i] }} />
                <div style={{ fontSize: 13, fontWeight: 600 }}>{title}</div>
              </div>
            ))}
          </div>
        ) : null}
      </div>
    </div>
  );
};

const Tab: React.FC<{ title: string; active?: boolean }> = ({ title, active }) => (
  <div
    style={{
      height: 31, padding: "0 14px", display: "flex", alignItems: "center", gap: 8, fontSize: 13, fontWeight: 500,
      color: active ? C.text : C.muted, backgroundColor: active ? C.window : "transparent", borderRadius: `${R}px ${R}px 0 0`,
      maxWidth: 210,
    }}
  >
    <span style={{ width: 12, height: 12, borderRadius: 3, backgroundColor: active ? "#3D6B5A" : "#3A3A44", flexShrink: 0 }} />
    <span style={{ whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{title}</span>
  </div>
);

/** The "video": a court seen from above, two paddles trading a ball. Flat shapes only. */
const Rally: React.FC<{ t: number; w: number; h: number }> = ({ t, w, h }) => {
  const period = 1.1;
  const phase = (t % (2 * period)) / period; // 0..2
  const leg = phase < 1 ? phase : 2 - phase;
  const bx = 0.1 + 0.8 * leg;
  const by = 0.5 + 0.28 * Math.sin(t * 2.3);
  const p1 = 0.5 + 0.26 * Math.sin(t * 2.3 - 0.4);
  const p2 = 0.5 + 0.26 * Math.sin(t * 2.3 + 0.3);
  const progress = 0.41 + t * 0.003;
  return (
    <div style={{ width: w, height: h, borderRadius: R, overflow: "hidden", position: "relative", backgroundColor: "#173B30" }}>
      <div style={{ position: "absolute", inset: h * 0.08, border: "2px solid rgba(255,255,255,0.35)", borderRadius: 4 }} />
      <div style={{ position: "absolute", left: w / 2 - 1, top: h * 0.08, width: 2, height: h * 0.84, backgroundColor: "rgba(255,255,255,0.35)" }} />
      <div style={{ position: "absolute", left: w * 0.06, top: h * p1 - h * 0.11, width: w * 0.018, height: h * 0.22, borderRadius: 4, backgroundColor: "#F1EFE6" }} />
      <div style={{ position: "absolute", left: w * 0.922, top: h * p2 - h * 0.11, width: w * 0.018, height: h * 0.22, borderRadius: 4, backgroundColor: "#F1EFE6" }} />
      <div style={{ position: "absolute", left: w * bx - h * 0.025, top: h * by - h * 0.025, width: h * 0.05, height: h * 0.05, borderRadius: "50%", backgroundColor: "#E7F35A" }} />
      <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 5, backgroundColor: "rgba(255,255,255,0.18)" }}>
        <div style={{ width: `${progress * 100}%`, height: "100%", backgroundColor: "#F1EFE6" }} />
      </div>
    </div>
  );
};
