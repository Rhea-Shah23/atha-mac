import React from "react";
import { interpolate, useCurrentFrame } from "remotion";
import type { Format } from "../types";
import { config } from "../video.config";
import { fontFamily } from "../theme";

/** "Deep in code, a *casual* message" -> the starred words in the accent color. */
export const Styled: React.FC<{ text: string }> = ({ text }) => (
  <>
    {text.split(/(\*[^*]+\*)/g).filter(Boolean).map((part, i) =>
      part.startsWith("*") && part.endsWith("*")
        ? <span key={i} style={{ color: config.colors.accent }}>{part.slice(1, -1)}</span>
        : <React.Fragment key={i}>{part}</React.Fragment>,
    )}
  </>
);

/** Text in the caption area: centered in the band below the footage, or on a dark pill over it. */
const CaptionBox: React.FC<{ format: Format; size: number; weight: number; animate: boolean; children: React.ReactNode }> = ({ format, size, weight, animate, children }) => {
  const frame = useCurrentFrame();
  const a = format.captionArea;
  const enter = animate ? interpolate(frame, [0, 5], [0, 1], { extrapolateRight: "clamp" }) : 1;
  const overlay = format.captionMode === "overlay";
  return (
    <div
      style={{
        position: "absolute", left: a.x, top: a.y, width: a.w, height: a.h,
        display: "flex", alignItems: overlay ? "flex-end" : "center", justifyContent: "center",
      }}
    >
      <div
        style={{
          fontFamily, fontWeight: weight, fontSize: size, lineHeight: 1.2, letterSpacing: -0.3,
          color: config.colors.text, textAlign: "center", textWrap: "balance",
          opacity: enter, transform: `translateY(${(1 - enter) * 14}px)`,
          ...(overlay
            ? { backgroundColor: "rgba(10,10,16,0.88)", padding: `${size * 0.38}px ${size * 0.6}px`, borderRadius: size * 0.45 }
            : {}),
        }}
      >
        {children}
      </div>
    </div>
  );
};

export const Caption: React.FC<{ format: Format; text: string }> = ({ format, text }) => (
  <CaptionBox format={format} size={format.captionSize} weight={700} animate>
    <Styled text={text} />
  </CaptionBox>
);

/** The hook line. Fully visible on frame 0: no fade, so the loop lands on an identical frame. */
export const Headline: React.FC<{ format: Format; text: string }> = ({ format, text }) => (
  <CaptionBox format={format} size={format.headlineSize} weight={800} animate={false}>
    <Styled text={text} />
  </CaptionBox>
);
