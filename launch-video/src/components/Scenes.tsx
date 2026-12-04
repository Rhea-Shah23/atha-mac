import React from "react";
import { AbsoluteFill, Freeze, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { footageScene, sec, sceneFrames } from "../timeline";
import type { CloseScene, FootageScene, Format, StatsScene } from "../types";
import { config } from "../video.config";
import { fontFamily } from "../theme";
import { Caption, Headline } from "./Captions";
import { ClipView } from "./ClipView";

export const FootageSceneView: React.FC<{ scene: FootageScene; format: Format }> = ({ scene, format }) => {
  const v = format.viewport;
  const len = sceneFrames(scene);
  let at = 0;
  return (
    <AbsoluteFill style={{ backgroundColor: config.colors.background }}>
      <div style={{ position: "absolute", left: v.x, top: v.y, width: v.w, height: v.h, overflow: "hidden" }}>
        {scene.clips.map((clip, i) => {
          const from = at;
          at += sec(clip.duration);
          return (
            <Sequence key={i} from={from} durationInFrames={sec(clip.duration)} layout="none">
              <AbsoluteFill><ClipView clip={clip} format={format} /></AbsoluteFill>
            </Sequence>
          );
        })}
      </div>
      {scene.headline ? <Headline format={format} text={scene.headline} /> : null}
      {(scene.captions ?? []).map((c, i) => {
        const from = sec(c.from ?? 0);
        const to = c.to === undefined ? len : sec(c.to);
        return (
          <Sequence key={i} from={from} durationInFrames={Math.max(1, to - from)} layout="none">
            <Caption format={format} text={c.text} />
          </Sequence>
        );
      })}
    </AbsoluteFill>
  );
};

/** A quick spring in (8 frames), never a slow fade. */
function useEnter(delay: number) {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: frame - delay, fps, config: { damping: 200, stiffness: 260 }, durationInFrames: 8 });
}

const Glow: React.FC = () => (
  <AbsoluteFill style={{ background: `radial-gradient(60% 45% at 50% 42%, ${config.colors.accent}26, transparent 70%)` }} />
);

export const StatsSceneView: React.FC<{ scene: StatsScene; format: Format }> = ({ scene, format }) => {
  const s = format.cardScale;
  const kicker = useEnter(0);
  return (
    <AbsoluteFill style={{ backgroundColor: config.colors.background, fontFamily, alignItems: "center", justifyContent: "center" }}>
      <Glow />
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 36 * s }}>
        <div style={{ fontSize: 48 * s, fontWeight: 600, color: config.colors.muted, opacity: kicker }}>{scene.kicker}</div>
        {scene.stats.map((st, i) => <StatRow key={i} value={st.value} label={st.label} index={i} s={s} />)}
      </div>
    </AbsoluteFill>
  );
};

const StatRow: React.FC<{ value: string; label: string; index: number; s: number }> = ({ value, label, index, s }) => {
  const p = useEnter(3 + index * 5);
  return (
    <div style={{ display: "flex", flexDirection: "column", alignItems: "center", opacity: p, transform: `translateY(${(1 - p) * 30}px)` }}>
      <div style={{ fontSize: 200 * s, fontWeight: 800, lineHeight: 1, letterSpacing: -6 * s, color: config.colors.accent }}>{value}</div>
      <div style={{ fontSize: 60 * s, fontWeight: 700, color: config.colors.text, marginTop: 6 * s }}>{label}</div>
    </div>
  );
};

/** Close card over a blurred still of the hook's first frame. The blur clears at the very end and the last
 *  frame is the hook's frame 0, so X's auto-loop cuts back to the start without a jump. */
export const CloseSceneView: React.FC<{ scene: CloseScene; format: Format }> = ({ scene, format }) => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const s = format.cardScale;
  const end = durationInFrames - 1;
  const clear = interpolate(frame, [end - 12, end], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  const cardOut = interpolate(frame, [end - 12, end - 4], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  const enter = useEnter(0);
  const loop = footageScene(scene.loopTo);
  return (
    <AbsoluteFill style={{ backgroundColor: config.colors.background }}>
      <AbsoluteFill style={{ filter: clear < 1 ? `blur(${(1 - clear) * 30}px)` : undefined, transform: `scale(${interpolate(clear, [0, 1], [1.08, 1])})` }}>
        <Freeze frame={0}><FootageSceneView scene={loop} format={format} /></Freeze>
      </AbsoluteFill>
      <AbsoluteFill style={{ backgroundColor: config.colors.background, opacity: 0.88 * (1 - clear) }} />
      <AbsoluteFill
        style={{
          fontFamily, color: config.colors.text, alignItems: "center", justifyContent: "center", textAlign: "center",
          opacity: cardOut * enter, transform: `scale(${interpolate(enter, [0, 1], [0.97, 1])})`,
        }}
      >
        <Img src={staticFile("brand/logo.png")} style={{ width: 150 * s, height: 150 * s }} />
        <div style={{ fontSize: 128 * s, fontWeight: 800, letterSpacing: -3 * s, marginTop: 8 * s }}>{scene.title}</div>
        <div style={{ fontSize: 52 * s, fontWeight: 700, maxWidth: 900 * s, lineHeight: 1.2, textWrap: "balance" }}>{scene.tagline}</div>
        <div style={{ fontSize: 36 * s, fontWeight: 500, color: config.colors.muted, marginTop: 18 * s }}>{scene.detail}</div>
        <div
          style={{
            marginTop: 44 * s, fontSize: 42 * s, fontWeight: 700, padding: `${18 * s}px ${34 * s}px`,
            borderRadius: 999, border: `3px solid ${config.colors.accent}`, backgroundColor: "rgba(10,10,16,0.7)",
          }}
        >
          {scene.link}
        </div>
        <div style={{ fontSize: 44 * s, fontWeight: 700, color: config.colors.accent, marginTop: 24 * s }}>{scene.handle}</div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
