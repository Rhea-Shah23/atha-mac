import React from "react";
import { AbsoluteFill, Freeze, Img, OffthreadVideo, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { cameraAt, placement } from "../camera";
import { footageInfo, stillInfo } from "../media";
import type { Clip, FootageClip, Format, Highlight, Redaction, SimClip, StillClip } from "../types";
import { config } from "../video.config";
import { Chip } from "./Chip";
import { Placeholder } from "./Placeholder";
import { SIM_SIZE, SimDesktop } from "./SimDesktop";

/** One clip inside the viewport: a real recording, a screenshot Atha rendered, or the simulated desktop. */
export const ClipView: React.FC<{ clip: Clip; format: Format }> = ({ clip, format }) => {
  if (clip.kind === "sim") return <SimClipView clip={clip} format={format} />;
  if (clip.kind === "still") return <StillClipView clip={clip} format={format} />;
  return <FootageClipView clip={clip} format={format} />;
};

const SimClipView: React.FC<{ clip: SimClip; format: Format }> = ({ clip, format }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return (
    <Stage clip={clip} format={format} src={SIM_SIZE} t={frame / fps} speed={1} label={config.chips.simulated}>
      <SimDesktop clip={clip} />
    </Stage>
  );
};

const StillClipView: React.FC<{ clip: StillClip; format: Format }> = ({ clip, format }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const info = stillInfo(clip.image);
  if (!info) throw new Error(`docs/assets/${clip.image} is missing or unreadable`);
  return (
    <Stage clip={clip} format={format} src={info} t={frame / fps} speed={1} label={config.chips.still} background={config.colors.background}>
      <Img src={staticFile(`stills/${clip.image}`)} style={{ width: info.width, height: info.height, display: "block" }} />
    </Stage>
  );
};

const FootageClipView: React.FC<{ clip: FootageClip; format: Format }> = ({ clip, format }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const info = footageInfo(clip.file);
  if (!info) return <Placeholder clip={clip} format={format} />;

  const speed = clip.speed ?? 1;
  // How long the recording can actually play here; after that its last frame holds.
  const playable = Math.min(
    clip.duration,
    clip.out !== undefined ? (clip.out - clip.in) / speed : Infinity,
    Math.max(0, (info.duration - clip.in) / speed - 2 / fps),
  );
  const playableFrames = Math.max(1, Math.floor(playable * fps));
  const f = Math.min(frame, playableFrames - 1);
  const video = (
    <OffthreadVideo
      src={staticFile(`footage/${clip.file}`)}
      trimBefore={Math.round(clip.in * fps)}
      playbackRate={speed}
      muted
      style={{ width: info.width, height: info.height, display: "block" }}
    />
  );
  return (
    <Stage clip={clip} format={format} src={info} t={clip.in + (f / fps) * speed} speed={speed} label={config.chips.realFootage}>
      {frame < playableFrames ? video : <Freeze frame={playableFrames - 1}>{video}</Freeze>}
    </Stage>
  );
};

/** Puts content of a given size in the viewport under the camera, with highlights, blur boxes and chips.
 *  `t` is the clip's own clock: raw-recording seconds for footage, seconds from the clip start otherwise. */
const Stage: React.FC<{
  clip: Clip; format: Format; src: { width: number; height: number }; t: number; speed: number;
  label: string | null; background?: string; children: React.ReactNode;
}> = ({ clip, format, src, t, speed, label, background, children }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const { scale, left, top } = placement(cameraAt(clip.camera, t), src, format.viewport);
  const chips: string[] = [];
  if (config.chips.showSpeed && speed !== 1) chips.push(`${speed}x`);
  return (
    <AbsoluteFill style={{ overflow: "hidden", backgroundColor: background ?? "#000" }}>
      <div
        style={{
          position: "absolute", left: 0, top: 0, width: src.width, height: src.height,
          transform: `translate(${left}px, ${top}px) scale(${scale})`, transformOrigin: "0 0",
        }}
      >
        {children}
        {(clip.redactions ?? []).filter((r) => active(r, t)).map((r, i) => (
          <RedactionBox key={i} r={r} src={src} scale={scale} />
        ))}
        {(clip.highlights ?? []).filter((h) => t >= h.from && t <= h.to).map((h, i) => (
          <HighlightMark key={i} h={h} src={src} scale={scale} age={(t - h.from) / speed} />
        ))}
      </div>
      <div style={{ position: "absolute", left: chipInset(format), top: chipInset(format), display: "flex", gap: 12 }}>
        {label ? <Chip format={format} dot={clip.kind === "footage"}>{label}</Chip> : null}
        {chips.map((c) => <Chip key={c} format={format}>{c}</Chip>)}
        {clip.chip && frame < 1.5 * fps ? <Chip format={format} accent>{clip.chip}</Chip> : null}
      </div>
    </AbsoluteFill>
  );
};

export const chipInset = (format: Format) => (format.width > 1500 ? 44 : 32);

function active(r: Redaction, t: number) {
  return (r.from === undefined || t >= r.from) && (r.to === undefined || t <= r.to);
}

const RedactionBox: React.FC<{ r: Redaction; src: { width: number; height: number }; scale: number }> = ({ r, src, scale }) => {
  const style: React.CSSProperties = {
    position: "absolute",
    left: r.x * src.width, top: r.y * src.height, width: r.w * src.width, height: r.h * src.height,
    borderRadius: 10 / scale,
  };
  if (r.style === "blur") {
    return <div style={{ ...style, backdropFilter: "blur(36px)", backgroundColor: "rgba(16,16,24,0.45)" }} />;
  }
  return <div style={{ ...style, backgroundColor: config.colors.panel }} />;
};

const HighlightMark: React.FC<{ h: Highlight; src: { width: number; height: number }; scale: number; age: number }> = ({ h, src, scale, age }) => {
  const { fps } = useVideoConfig();
  const pop = spring({ frame: Math.round(age * fps), fps, config: { damping: 14, stiffness: 220 }, durationInFrames: 9 });
  const stroke = 5 / scale; // the same thickness on screen at any zoom
  const accent = config.colors.accent;
  const glow = `0 0 ${18 / scale}px ${accent}`;
  const cx = h.x * src.width;
  const cy = h.y * src.height;

  if (h.kind === "box") {
    const w = (h.w ?? 0.2) * src.width;
    const hh = (h.h ?? 0.08) * src.height;
    const pad = 10 / scale;
    return (
      <div
        style={{
          position: "absolute", left: cx - w / 2 - pad, top: cy - hh / 2 - pad, width: w + pad * 2, height: hh + pad * 2,
          border: `${stroke}px solid ${accent}`, borderRadius: 0.012 * src.width, boxShadow: glow,
          opacity: pop, transform: `scale(${interpolate(pop, [0, 1], [1.06, 1])})`,
        }}
      />
    );
  }
  const r = (h.r ?? 0.03) * src.width;
  if (h.kind === "click") {
    const p = Math.min(1, age / 0.45);
    return (
      <>
        <div style={dot(cx, cy, r * 0.45, { backgroundColor: accent, opacity: 0.85 * (1 - p) })} />
        <div style={dot(cx, cy, r * interpolate(p, [0, 1], [0.5, 1.4]), { border: `${stroke}px solid ${accent}`, opacity: 1 - p })} />
      </>
    );
  }
  return <div style={dot(cx, cy, r * interpolate(pop, [0, 1], [1.4, 1]), { border: `${stroke}px solid ${accent}`, boxShadow: glow, opacity: pop })} />;
};

function dot(cx: number, cy: number, r: number, extra: React.CSSProperties): React.CSSProperties {
  return { position: "absolute", left: cx - r, top: cy - r, width: r * 2, height: r * 2, borderRadius: "50%", ...extra };
}
