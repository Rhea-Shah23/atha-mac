import React from "react";
import { AbsoluteFill } from "remotion";
import type { FootageClip, Format } from "../types";
import { config } from "../video.config";
import { fontFamily, mono } from "../theme";

/** Stands in for a recording that is not in footage/ yet, and says exactly what to record. */
export const Placeholder: React.FC<{ clip: FootageClip; format: Format }> = ({ clip, format }) => {
  const u = format.viewport.w / 1080; // scale type with the viewport width
  return (
    <AbsoluteFill
      style={{
        background: "repeating-linear-gradient(135deg, #12121A 0 28px, #171722 28px 56px)",
        alignItems: "center", justifyContent: "center", fontFamily, color: config.colors.text,
      }}
    >
      <div
        style={{
          width: "82%", padding: 44 * u, borderRadius: 28 * u, backgroundColor: "rgba(10,10,16,0.9)",
          border: `3px dashed ${config.colors.accent}`, display: "flex", flexDirection: "column", gap: 18 * u,
        }}
      >
        <div style={{ fontWeight: 800, fontSize: 30 * u, letterSpacing: 2, color: config.colors.accent }}>
          PLACEHOLDER · {clip.shot}
        </div>
        <div style={{ fontFamily: mono, fontSize: 30 * u }}>footage/{clip.file}</div>
        <div style={{ fontWeight: 600, fontSize: 34 * u, lineHeight: 1.3 }}>{clip.needs}</div>
        <div style={{ fontSize: 26 * u, color: config.colors.muted }}>
          trim in {clip.in.toFixed(1)} s · {clip.duration.toFixed(1)} s on screen · {clip.speed ?? 1}x
        </div>
      </div>
    </AbsoluteFill>
  );
};
