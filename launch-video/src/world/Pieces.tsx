import React from "react";
import { clamp, expoOut, lerp, springAt } from "../ease";
import { CURSOR, HELD, T, type FormatId } from "../story";
import { C, LAYOUT, R, sans, shadow, tight } from "../theme";
import { AppTile, Lights, TrayGlyph } from "./Desktop";

/** The mouse pointer, gliding between keys (ease-out-expo), with a soft click ripple. */
export const Cursor: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  const c = CURSOR[format];
  if (!c.show.some(([a, b]) => t >= a && t < b)) return null;
  let x = c.keys[0].x;
  let y = c.keys[0].y;
  let lastClick: number | undefined;
  for (const k of c.keys) {
    if (t < k.t) break;
    const p = k.dur ? expoOut(clamp((t - k.t) / k.dur)) : 1;
    x = lerp(x, k.x, p);
    y = lerp(y, k.y, p);
    if (k.click) lastClick = k.t;
  }
  const since = lastClick !== undefined ? t - lastClick : Infinity;
  const press = since < 0.09 ? 0.86 : 1;
  const ripple = since < 0.45 ? since / 0.45 : null;
  return (
    <>
      {ripple !== null ? (
        <div style={{
          position: "absolute", left: x - 26 * expoOut(ripple), top: y - 26 * expoOut(ripple), width: 52 * expoOut(ripple), height: 52 * expoOut(ripple),
          borderRadius: "50%", border: "2px solid rgba(237,237,234,0.85)", opacity: 1 - ripple, boxSizing: "border-box",
        }} />
      ) : null}
      <svg width="20" height="30" viewBox="0 0 20 30" style={{ position: "absolute", left: x - 2, top: y - 2, transform: `scale(${press})`, transformOrigin: "2px 2px", filter: "drop-shadow(0 2px 3px rgba(0,0,0,0.5))" }}>
        <path d="M2 2v22.5l5.6-5.4 3.6 8.4 3.6-1.6-3.5-8.2h7.8z" fill="#FFFFFF" stroke="#111114" strokeWidth="1.4" strokeLinejoin="round" />
      </svg>
    </>
  );
};

/** The app switcher (Command-Tab): two tiles, selection moves to the browser. */
export const Switcher: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  if (t < T.switcherAt || t >= T.browserAt) return null;
  const pos = LAYOUT[format].switcher;
  const p = springAt(t, T.switcherAt, true);
  const onBrowser = t >= T.switcherAt + 0.32;
  const tile = 84;
  return (
    <div
      style={{
        position: "absolute", left: pos.x - 120, top: pos.y - 70, width: 240, height: 140, borderRadius: R, backgroundColor: "rgba(30,30,37,0.97)",
        boxShadow: `${shadow}, inset 0 0 0 1px rgba(255,255,255,0.08)`, display: "flex", alignItems: "center", justifyContent: "center", gap: 24,
        transform: `scale(${lerp(0.85, 1, p)})`, opacity: clamp(p * 2),
      }}
    >
      {(["Editor", "Browser"] as const).map((app) => {
        const sel = (app === "Browser") === onBrowser;
        return (
          <div key={app} style={{ padding: 8, borderRadius: R, backgroundColor: sel ? "rgba(255,255,255,0.12)" : "transparent" }}>
            <AppTile app={app} size={tile} />
          </div>
        );
      })}
    </div>
  );
};

/** Atha's Digest window, rebuilt from DigestView.swift: tabs, the three-bucket summary, then held items
 *  grouped by sender with importance, time, body and the decision's reason. Strings follow the app. */
export const DigestWindow: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  if (t < T.digestOpen) return null;
  const r = LAYOUT[format].digest;
  const p = springAt(t, T.digestOpen, true);
  const wide = format === "16x9";
  const fs = wide ? 1 : 0.9;
  const rows: { imp: number; body: string; reason: string }[] = [
    { imp: 6, body: "dinner??", reason: "Plans for tonight, can wait until you're free (importance 6 < 8 in DEEP_FOCUS)" },
    { imp: 2, body: "PING", reason: "Casual ping (importance 2 < 8 in DEEP_FOCUS)" },
    { imp: 2, body: "?", reason: "Follow-up with no content (importance 2 < 8 in DEEP_FOCUS)" },
  ];
  const ignore = HELD.filter((m) => m.body !== "dinner??").map((m) => m.body);
  const hl = (from: number, to: number) => (t >= from && t < to ? springAt(t, from) : 0);
  return (
    <div
      style={{
        position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, borderRadius: R, overflow: "hidden",
        backgroundColor: C.window, boxShadow: `${shadow}, inset 0 0 0 1px ${C.line}`, fontFamily: sans, letterSpacing: tight, color: C.text,
        transform: `translateY(${(1 - p) * 120}px) scale(${lerp(0.94, 1, p)})`, opacity: clamp(p * 2.5),
      }}
    >
      <div style={{ height: 38, backgroundColor: C.chrome, display: "flex", alignItems: "center", padding: "0 14px", position: "relative", borderBottom: `1px solid ${C.line}` }}>
        <Lights />
        <span style={{ position: "absolute", left: 0, right: 0, textAlign: "center", fontSize: 13.5, fontWeight: 600, color: C.muted }}>Atha</span>
      </div>
      <div style={{ padding: wide ? "16px 22px" : "14px 16px", display: "flex", flexDirection: "column", gap: 14 * fs }}>
        <div style={{ display: "flex", justifyContent: "center" }}>
          <div style={{ display: "flex", backgroundColor: C.panel, borderRadius: R, padding: 3, fontSize: 13 * fs, fontWeight: 600 }}>
            <span style={{ padding: "5px 16px", borderRadius: R - 3, backgroundColor: "rgba(255,255,255,0.12)" }}>Digest (6)</span>
            <span style={{ padding: "5px 16px", color: C.muted }}>Context</span>
          </div>
        </div>
        <div style={{ backgroundColor: C.panel, borderRadius: R, padding: wide ? "14px 16px" : "12px 13px", display: "flex", flexDirection: "column", gap: 6 * fs, fontSize: 13.5 * fs }}>
          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <TrayGlyph size={16} color={C.accent} full />
            <span style={{ fontWeight: 600, fontSize: 14.5 * fs }}>6 held: 1 may need a decision, 0 informational, 5 to skip.</span>
          </div>
          <Bucket label="Needs a decision (1)" color={C.danger} items={["Chat: Jess · dinner??"]} hl={hl(28.55, 30.2)} />
          <Bucket label="Can ignore (5)" color={C.muted} items={ignore.map((b) => `Chat: Jess · ${b}`)} />
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 8, fontSize: 16 * fs, borderBottom: `1px solid ${C.line}`, paddingBottom: 8, position: "relative" }}>
          <span style={{ fontWeight: 700 }}>Chat</span>
          <span style={{ color: C.muted }}>· Jess</span>
          <span style={{ fontSize: 12, fontWeight: 700, padding: "1px 8px", borderRadius: R, backgroundColor: "rgba(255,255,255,0.1)", boxShadow: hl(30.55, 32.3) ? `0 0 0 ${2 * hl(30.55, 32.3)}px ${C.accent}` : undefined }}>6</span>
          <span style={{ flex: 1 }} />
          <span style={{ fontSize: 13, color: C.accent, fontWeight: 600 }}>Release</span>
        </div>
        {rows.map((row, i) => (
          <div key={i} style={{ display: "flex", flexDirection: "column", gap: 3, paddingBottom: 10 * fs, borderBottom: `1px solid ${C.line}` }}>
            <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
              <span style={{ width: 22, height: 20, borderRadius: 5, backgroundColor: "rgba(255,255,255,0.1)", fontSize: 12, fontWeight: 700, display: "flex", alignItems: "center", justifyContent: "center" }}>{row.imp}</span>
              <span style={{ fontWeight: 700, fontSize: 14 * fs }}>Jess</span>
              <span style={{ flex: 1 }} />
              <span style={{ fontSize: 12, color: C.muted }}>4:59 PM</span>
            </div>
            <span style={{ fontSize: 15 * fs, fontWeight: 500 }}>{row.body}</span>
            <span style={{ fontSize: 12 * fs, color: C.muted, lineHeight: 1.35 }}>{row.reason}</span>
          </div>
        ))}
      </div>
    </div>
  );
};

const Bucket: React.FC<{ label: string; color: string; items: string[]; hl?: number }> = ({ label, color, items, hl = 0 }) => (
  <div style={{ display: "flex", flexDirection: "column", gap: 2, borderRadius: R / 2, padding: "4px 6px", margin: "0 -6px", boxShadow: hl ? `0 0 0 ${2 * hl}px ${C.accent}` : undefined }}>
    <span style={{ fontSize: 12.5, fontWeight: 700, color }}>{label}</span>
    {items.map((it) => <span key={it} style={{ fontSize: 13, color: C.text }}>• {it}</span>)}
  </div>
);
