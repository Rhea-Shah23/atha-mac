import React from "react";
import { AbsoluteFill } from "remotion";
import { cameraAt, framing } from "./camera";
import { clamp, springAt } from "./ease";
import { CAPTIONS, CONTRAST_STACK, DIGEST_BANNER, HELD, T, TACOS, URGENT, type FormatId } from "./story";
import { C, SCREEN, sans, tight } from "./theme";
import { Banner } from "./world/Banners";
import { Browser } from "./world/Browser";
import { MenuBar, Wallpaper } from "./world/Desktop";
import { Editor } from "./world/Editor";
import { Cursor, DigestWindow, Switcher } from "./world/Pieces";

/** The desktop at time t, as the story has it. */
const World: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  const contrast = t >= T.contrastStart && t < T.contrastEnd;
  const browser = t >= T.browserAt;
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: SCREEN.w, height: SCREEN.h, overflow: "hidden" }}>
      <Wallpaper />
      {browser ? <Browser t={t} format={format} /> : <Editor t={t} format={format} frozenAt={contrast ? T.contrastStart + 0.5 : undefined} />}
      <DigestWindow t={t} format={format} />
      <MenuBar t={t} app={browser ? "Browser" : "Editor"} atha={!contrast} leisure={t >= T.timeJump} />
      {contrast
        ? CONTRAST_STACK.map((m, i) => <Banner key={m.id} m={{ ...m, outcome: "shown" }} t={t} slot={i} />)
        : (
          <>
            {HELD.map((m) => <Banner key={m.id} m={m} t={t} />)}
            <Banner m={URGENT} t={t} clickedAt={T.urgentClick} />
            <Banner m={TACOS} t={t} />
            <Banner m={DIGEST_BANNER} t={t} clickedAt={T.digestClick} />
          </>
        )}
      <Switcher t={t} format={format} />
      <Cursor t={t} format={format} />
    </div>
  );
};

/** Burned-in caption: bottom third, on a dark plate. The hook is fully on screen from frame 0. */
const Caption: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  const c = CAPTIONS.find((x) => t >= x.from && t < x.to);
  if (!c) return null;
  const p = c.from === 0 ? 1 : springAt(t, c.from);
  const tall = format === "9x16";
  const size = tall ? 72 : 78;
  return (
    <div style={{ position: "absolute", left: 0, right: 0, bottom: tall ? 300 : 92, display: "flex", justifyContent: "center", padding: "0 72px" }}>
      <div
        style={{
          fontFamily: sans, fontWeight: 700, fontSize: size, lineHeight: 1.12, letterSpacing: tight, color: C.text,
          textAlign: "center", textWrap: "balance", maxWidth: tall ? 900 : 1500,
          backgroundColor: "rgba(10,10,13,0.9)", padding: `${size * 0.3}px ${size * 0.5}px`, borderRadius: 24,
          boxShadow: "0 12px 40px rgba(0,0,0,0.45)",
          transform: `translateY(${(1 - p) * 26}px)`, opacity: c.from === 0 ? 1 : clamp(p * 3),
        }}
      >
        {c.text}
      </div>
    </div>
  );
};

/** "30 s later": the cut over the 20 s Atha needs before it calls a new activity a break. */
const TimeChip: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  if (t < T.timeJump || t >= T.timeJump + 1.5) return null;
  const p = springAt(t, T.timeJump);
  const m = format === "9x16" ? 72 : 88;
  return (
    <div
      style={{
        position: "absolute", left: m, top: m, fontFamily: sans, fontWeight: 700, fontSize: 40, letterSpacing: tight, color: C.bg,
        backgroundColor: C.text, padding: "12px 24px", borderRadius: 24, transform: `translateY(${(1 - p) * -20}px)`, opacity: clamp(p * 3),
      }}
    >
      30 s later
    </div>
  );
};

/** One frame of the story: the desktop under the virtual camera, then captions. */
export const Frame: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  const { s, tx, ty } = framing(format, cameraAt(format, t));
  return (
    <AbsoluteFill style={{ backgroundColor: C.bg, overflow: "hidden" }}>
      <div style={{ position: "absolute", left: 0, top: 0, width: SCREEN.w, height: SCREEN.h, transformOrigin: "0 0", transform: `translate(${tx}px, ${ty}px) scale(${s})` }}>
        <World t={t} format={format} />
      </div>
      <TimeChip t={t} format={format} />
      <Caption t={t} format={format} />
    </AbsoluteFill>
  );
};
