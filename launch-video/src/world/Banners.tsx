import React from "react";
import { clamp, expoOut, lerp, springAt } from "../ease";
import { FLIGHT, flightStart, type Msg } from "../story";
import { BANNER, C, COUNTER, R, sans, shadow, tight } from "../theme";
import { AppTile } from "./Desktop";

/** A notification banner in macOS proportions: icon tile, title, subtitle, body. */
const BannerCard: React.FC<{ m: Msg }> = ({ m }) => (
  <div
    style={{
      width: BANNER.w, height: BANNER.h, boxSizing: "border-box", borderRadius: R, backgroundColor: C.banner,
      boxShadow: `${shadow}, inset 0 0 0 1px rgba(255,255,255,0.09)`, display: "flex", alignItems: "center", gap: 12,
      padding: "0 16px 0 14px", fontFamily: sans, letterSpacing: tight, color: C.text,
    }}
  >
    <AppTile app={m.app} size={40} />
    <div style={{ flex: 1, minWidth: 0, display: "flex", flexDirection: "column", gap: 1 }}>
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "baseline" }}>
        <span style={{ fontSize: 15, fontWeight: 700 }}>{m.title}</span>
        <span style={{ fontSize: 12, color: C.muted }}>now</span>
      </div>
      <span style={{ fontSize: 13, fontWeight: 500, color: C.muted, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{m.subtitle}</span>
      <span style={{ fontSize: 14.5, fontWeight: 500, whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{m.body}</span>
    </div>
  </div>
);

/** Small accent tag attached to the left of a banner: Atha's decision, drawn as an annotation. */
const Tag: React.FC<{ label: string; p: number; icon: "held" | "through" }> = ({ label, p, icon }) => (
  <div
    style={{
      position: "absolute", left: 14, top: BANNER.h - 8, height: 28, borderRadius: R, padding: "0 11px 0 9px", zIndex: 2,
      display: "flex", alignItems: "center", gap: 6, backgroundColor: C.accent, color: C.accentInk, fontFamily: sans,
      fontSize: 14, fontWeight: 700, letterSpacing: tight, whiteSpace: "nowrap", boxShadow: shadow,
      opacity: clamp(p * 3), transform: `scale(${lerp(0.6, 1, p)})`, transformOrigin: "0% 0%",
    }}
  >
    <svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke={C.accentInk} strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round">
      {icon === "held" ? <path d="M3 8.5l3.2 3.2L13 4.8" /> : <><path d="M3 8h9.5" /><path d="M9 4.5L12.5 8 9 11.5" /></>}
    </svg>
    {label}
  </div>
);

/** One banner's whole life: slide in with a little overshoot, then held (tag, shrink into the counter),
 *  let through (tag, stays), or shown; it slides out when clicked or dismissed. */
export const Banner: React.FC<{ m: Msg; t: number; slot?: number; clickedAt?: number }> = ({ m, t, slot = 0, clickedAt }) => {
  if (t < m.at) return null;
  const inP = springAt(t, m.at, true);
  const x = (1 - inP) * (BANNER.w + 60);
  const y = BANNER.y + slot * (BANNER.h + BANNER.gap);

  let transform = `translate(${x}px, 0px)`;
  let opacity = 1;
  let tag: React.ReactNode = null;

  if (m.outcome === "held" && m.decided !== undefined && t >= m.decided) {
    const tagP = springAt(t, m.decided);
    const f0 = flightStart(m);
    const fp = t < f0 ? 0 : expoOut(clamp((t - f0) / FLIGHT));
    if (fp >= 1) return null;
    // Shrink toward the held counter in the menu bar.
    const cx = BANNER.x + BANNER.w / 2;
    const cy = y + BANNER.h / 2;
    const dx = (COUNTER.x - cx) * fp;
    const dy = (COUNTER.y - cy) * fp;
    transform = `translate(${x + dx}px, ${dy}px) scale(${lerp(1, 0.04, fp)})`;
    opacity = 1 - clamp((fp - 0.55) / 0.45);
    tag = <Tag label="Held" p={tagP} icon="held" />;
  }
  if (m.outcome === "through" && m.decided !== undefined && t >= m.decided) {
    tag = <Tag label="Let through" p={springAt(t, m.decided, true)} icon="through" />;
  }
  if (clickedAt !== undefined && t >= clickedAt) {
    const press = t < clickedAt + 0.1 ? 0.97 : 1;
    const out = expoOut(clamp((t - clickedAt - 0.1) / 0.35));
    if (out >= 1) return null;
    transform = `translate(${x + out * (BANNER.w + 80)}px, 0px) scale(${press})`;
    tag = null;
  } else if (m.gone !== undefined && t >= m.gone) {
    const out = expoOut(clamp((t - m.gone) / 0.35));
    if (out >= 1) return null;
    transform = `translate(${x + out * (BANNER.w + 80)}px, 0px)`;
    tag = null;
  }

  return (
    <div style={{ position: "absolute", left: BANNER.x, top: y, width: BANNER.w, height: BANNER.h, transform, opacity, transformOrigin: "50% 50%" }}>
      {tag}
      <BannerCard m={m} />
    </div>
  );
};
