import React from "react";
import { springAt } from "../ease";
import { HELD, T, landsAt } from "../story";
import { C, MENU_H, R, SCREEN, sans, tight } from "../theme";

/** Near-black abstract wallpaper: faint concentric contour lines, no gradients. */
export const Wallpaper: React.FC = () => (
  <div style={{ position: "absolute", inset: 0, backgroundColor: C.wall }}>
    <svg width={SCREEN.w} height={SCREEN.h} style={{ position: "absolute", inset: 0 }}>
      {Array.from({ length: 22 }, (_, i) => (
        <circle key={i} cx={-120} cy={980} r={140 + i * 58} fill="none" stroke={C.wallLine} strokeWidth={1.2} />
      ))}
    </svg>
  </div>
);

export const MenuBar: React.FC<{ t: number; app: string; atha: boolean; leisure: boolean }> = ({ t, app, atha, leisure }) => (
  <div
    style={{
      position: "absolute", left: 0, top: 0, width: SCREEN.w, height: MENU_H, backgroundColor: "rgba(14,14,18,0.94)",
      borderBottom: `1px solid ${C.line}`, display: "flex", alignItems: "center", gap: 22, padding: "0 18px",
      boxSizing: "border-box", fontFamily: sans, fontSize: 14, color: C.text, letterSpacing: tight,
    }}
  >
    <span style={{ fontWeight: 700 }}>{app}</span>
    {["File", "Edit", "View", "Window", "Help"].map((m) => <span key={m} style={{ fontWeight: 500 }}>{m}</span>)}
    <div style={{ position: "absolute", right: 18, top: 0, height: MENU_H, display: "flex", alignItems: "center", gap: 16 }}>
      {atha ? <AthaItem t={t} leisure={leisure} /> : null}
      <WifiGlyph />
      <BatteryGlyph />
      <span style={{ fontWeight: 500, fontVariantNumeric: "tabular-nums", width: 92, textAlign: "right" }}>
        {t >= T.clockFlip ? "Thu 5:00 PM" : "Thu 4:59 PM"}
      </span>
    </div>
  </div>
);

/** Atha's menu bar item: tray, state and score, and the held count, in the app's format ("Focus .8 · 6").
 *  Drawn as an accent pill so it reads at phone size. */
const AthaItem: React.FC<{ t: number; leisure: boolean }> = ({ t, leisure }) => {
  const count = HELD.filter((m) => landsAt(m) <= t).length;
  const lastLand = HELD.map(landsAt).filter((x) => x <= t).pop();
  const bump = lastLand !== undefined ? 1 + 0.12 * Math.max(0, 1 - (t - lastLand) / 0.25) : 1;
  const stateFlip = leisure ? springAt(t, T.timeJump) : 0;
  const reveal = springAt(t, landsAt(HELD[0]));
  return (
    <div
      style={{
        height: 24, borderRadius: Math.min(R, 12), padding: "0 10px 0 8px", display: "flex", alignItems: "center", gap: 7 * 1,
        backgroundColor: "rgba(140,143,255,0.16)", boxShadow: `inset 0 0 0 1px rgba(140,143,255,0.45)`,
        transform: `scale(${bump})`, transformOrigin: "80% 50%",
      }}
    >
      <TrayGlyph size={17} color={C.accent} full={count > 0} />
      <Roll from="Focus .8" to="Free .4" p={stateFlip} width={64} />
      {/* Like the app, " · N" only appears once something is held. */}
      <span style={{ display: "inline-flex", alignItems: "center", gap: 7, overflow: "hidden", width: 24 * reveal, opacity: reveal }}>
        <span style={{ color: C.faint, fontWeight: 600 }}>·</span>
        <Counter t={t} count={count} />
      </span>
    </div>
  );
};

/** Text that rolls up from one value to the next. */
const Roll: React.FC<{ from: string; to: string; p: number; width: number }> = ({ from, to, p, width }) => (
  <span style={{ position: "relative", display: "inline-block", width, height: 18, overflow: "hidden", fontWeight: 650, fontVariantNumeric: "tabular-nums" }}>
    <span style={{ position: "absolute", left: 0, top: -p * 18, lineHeight: "18px" }}>{from}<br />{to}</span>
  </span>
);

/** The held count: the digit rolls up when a banner lands. */
const Counter: React.FC<{ t: number; count: number }> = ({ t, count }) => {
  const lastLand = HELD.map(landsAt).filter((x) => x <= t).pop();
  const p = lastLand !== undefined ? springAt(t, lastLand) : 1;
  const shown = count - 1 + p; // fractional while rolling
  return (
    <span style={{ position: "relative", display: "inline-block", width: 10, height: 18, overflow: "hidden", fontWeight: 700, color: C.accent, fontVariantNumeric: "tabular-nums" }}>
      <span style={{ position: "absolute", left: 0, top: -Math.max(0, shown) * 18, lineHeight: "18px" }}>
        {Array.from({ length: 10 }, (_, i) => <React.Fragment key={i}>{i}<br /></React.Fragment>)}
      </span>
    </span>
  );
};

export const TrayGlyph: React.FC<{ size: number; color: string; full?: boolean; ink?: string }> = ({ size, color, full, ink = C.bg }) => (
  <svg width={size} height={size * 0.8} viewBox="0 0 20 16">
    <path d="M3.2 1.5h13.6l2.7 7.4V14.5H.5V8.9z" fill={color} />
    <path d="M.5 8.9h5.6a3.9 3.3 0 0 0 7.8 0h5.6" fill="none" stroke={ink} strokeWidth="1.5" />
    {full ? <><rect x="5.4" y="3.6" width="9.2" height="1.4" rx=".7" fill={ink} /><rect x="5.4" y="5.9" width="9.2" height="1.4" rx=".7" fill={ink} /></> : null}
  </svg>
);

const WifiGlyph: React.FC = () => (
  <svg width="18" height="14" viewBox="0 0 18 14" fill="none" stroke={C.text} strokeWidth="1.8" strokeLinecap="round">
    <path d="M1.6 5a10.4 10.4 0 0 1 14.8 0" /><path d="M4.3 8a6.6 6.6 0 0 1 9.4 0" /><circle cx="9" cy="11.4" r="1.3" fill={C.text} stroke="none" />
  </svg>
);

const BatteryGlyph: React.FC = () => (
  <svg width="27" height="13" viewBox="0 0 27 13">
    <rect x=".7" y=".7" width="22.6" height="11.6" rx="3" fill="none" stroke={C.text} strokeOpacity=".5" strokeWidth="1.2" />
    <rect x="2.4" y="2.4" width="15" height="8.2" rx="1.6" fill={C.text} />
    <rect x="24.3" y="4.3" width="1.8" height="4.4" rx=".9" fill={C.text} fillOpacity=".5" />
  </svg>
);

/** App icon tiles: plain glyphs on flat tiles, fictional apps only. */
export const AppTile: React.FC<{ app: "Chat" | "Mail" | "Atha" | "Editor" | "Browser"; size: number }> = ({ app, size }) => {
  const bg = { Chat: "#2F7D64", Mail: "#3B5B8C", Atha: C.accent, Editor: "#2A2A33", Browser: "#2E4A5C" }[app];
  const s = size;
  if (app === "Atha") {
    return (
      <div style={{ width: s, height: s, borderRadius: s * 0.24, backgroundColor: bg, display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0 }}>
        <TrayGlyph size={s * 0.62} color={C.accentInk} full ink={C.accent} />
      </div>
    );
  }
  return (
    <div style={{ width: s, height: s, borderRadius: s * 0.24, backgroundColor: bg, display: "flex", alignItems: "center", justifyContent: "center", flexShrink: 0 }}>
      <svg width={s * 0.58} height={s * 0.58} viewBox="0 0 24 24" fill="none" stroke="#FFFFFF" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
        {app === "Chat" ? <path d="M4 6.5A2.5 2.5 0 0 1 6.5 4h11A2.5 2.5 0 0 1 20 6.5v7a2.5 2.5 0 0 1-2.5 2.5H11l-4.5 4v-4A2.5 2.5 0 0 1 4 13.5z" fill="#FFFFFF" stroke="none" /> : null}
        {app === "Mail" ? <><rect x="3" y="5.5" width="18" height="13" rx="2.2" /><path d="M3.5 7l8.5 6 8.5-6" /></> : null}
        {app === "Editor" ? <><path d="M8.5 7.5L4 12l4.5 4.5" /><path d="M15.5 7.5L20 12l-4.5 4.5" /><path d="M13.2 5.5l-2.4 13" /></> : null}
        {app === "Browser" ? <><circle cx="12" cy="12" r="8.5" /><path d="M3.5 12h17" /><path d="M12 3.5c2.6 2.4 3.8 5.2 3.8 8.5s-1.2 6.1-3.8 8.5c-2.6-2.4-3.8-5.2-3.8-8.5s1.2-6.1 3.8-8.5z" /></> : null}
      </svg>
    </div>
  );
};

/** Small caption-free helper used by windows: the three window buttons. */
export const Lights: React.FC = () => (
  <div style={{ display: "flex", gap: 8 }}>
    {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => <span key={c} style={{ width: 12, height: 12, borderRadius: 6, backgroundColor: c }} />)}
  </div>
);
