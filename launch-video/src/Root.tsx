import React from "react";
import { AbsoluteFill, Composition } from "remotion";
import { Frame } from "./Frame";
import { Main } from "./Main";
import { FPS, TOTAL } from "./story";
import { OUT } from "./theme";

/** The moment used for the 1280x720 thumbnail: Prof. Chen let through, six held. */
export const THUMB_T = 15.7;

const Thumbnail: React.FC = () => (
  <AbsoluteFill>
    <div style={{ position: "absolute", left: 0, top: 0, width: 1920, height: 1080, flexShrink: 0, transform: `scale(${1280 / 1920})`, transformOrigin: "0 0" }}>
      <Frame t={THUMB_T} format="16x9" />
    </div>
  </AbsoluteFill>
);

export const Root: React.FC = () => (
  <>
    <Composition id="Launch-16x9" component={Main} durationInFrames={TOTAL * FPS} fps={FPS} {...OUT["16x9"]} defaultProps={{ format: "16x9" as const, withAudio: true }} />
    <Composition id="Launch-9x16" component={Main} durationInFrames={TOTAL * FPS} fps={FPS} {...OUT["9x16"]} defaultProps={{ format: "9x16" as const, withAudio: true }} />
    <Composition id="Thumbnail" component={Thumbnail} durationInFrames={1} fps={FPS} width={1280} height={720} />
  </>
);
