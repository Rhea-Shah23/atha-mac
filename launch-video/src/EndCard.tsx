import React from "react";
import { AbsoluteFill } from "remotion";
import { clamp, expoInOut, lerp, springAt } from "./ease";
import { FPS, T, TOTAL, type FormatId } from "./story";
import { C, sans, tight } from "./theme";
import { Frame } from "./Frame";
import { TrayGlyph } from "./world/Desktop";

/** End frame over a blurred still of frame 0. In the last half second the card leaves and the blur clears,
 *  so the final frame is frame 0 and X's loop cuts back to the hook without a jump. */
export const EndCard: React.FC<{ t: number; format: FormatId }> = ({ t, format }) => {
  const last = TOTAL - 1 / FPS;
  const clear = expoInOut(clamp((t - (last - 0.5)) / 0.5));
  // Staggered so the card keeps changing: wordmark, then the line, then the ask; a slow push throughout.
  const enter = springAt(t, T.endStart);
  const line = springAt(t, T.endStart + 0.45);
  const ask = springAt(t, T.endStart + 1.3);
  const push = 1 + 0.035 * clamp((t - T.endStart) / (TOTAL - T.endStart));
  const tall = format === "9x16";
  return (
    <AbsoluteFill style={{ backgroundColor: C.bg }}>
      <AbsoluteFill style={{ filter: clear < 1 ? `blur(${(1 - clear) * 28}px)` : undefined, transform: `scale(${lerp(1.06, 1, clear)})` }}>
        <Frame t={0} format={format} />
      </AbsoluteFill>
      <AbsoluteFill style={{ backgroundColor: C.bg, opacity: 0.86 * (1 - clear) }} />
      <AbsoluteFill
        style={{
          alignItems: "center", justifyContent: "center", textAlign: "center", fontFamily: sans, letterSpacing: tight, color: C.text,
          opacity: 1 - clamp(clear * 1.6), transform: `translateY(${(1 - enter) * 60 + clear * 40}px) scale(${push})`,
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: 26 }}>
          <TrayGlyph size={104} color={C.accent} full ink={C.bg} />
          <span style={{ fontSize: 150, fontWeight: 800, letterSpacing: "-0.04em" }}>Atha</span>
        </div>
        <div style={{ fontSize: tall ? 60 : 64, fontWeight: 650, marginTop: 30, maxWidth: tall ? 860 : 1400, lineHeight: 1.12, textWrap: "balance", opacity: clamp(line * 3), transform: `translateY(${(1 - line) * 30}px)` }}>
          Your Mac knows when you're focused.
        </div>
        <div style={{ fontSize: 42, fontWeight: 600, color: C.accent, marginTop: 34, opacity: clamp(ask * 3), transform: `translateY(${(1 - ask) * 24}px)` }}>Link in reply.</div>
        <div style={{ position: "absolute", bottom: tall ? 170 : 70, fontSize: 28, fontWeight: 500, color: C.faint }}>
          An animation of how Atha works.
        </div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
