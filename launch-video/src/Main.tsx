import React from "react";
import { AbsoluteFill, Audio, staticFile, useCurrentFrame } from "remotion";
import { EndCard } from "./EndCard";
import { Frame } from "./Frame";
import { FPS, T, type FormatId } from "./story";

export type MainProps = { format: FormatId; withAudio: boolean };

export const Main: React.FC<MainProps> = ({ format, withAudio }) => {
  const t = useCurrentFrame() / FPS;
  return (
    <AbsoluteFill>
      {t < T.endStart ? <Frame t={t} format={format} /> : <EndCard t={t} format={format} />}
      {withAudio ? <Audio src={staticFile("audio/soundtrack.wav")} /> : null}
    </AbsoluteFill>
  );
};
