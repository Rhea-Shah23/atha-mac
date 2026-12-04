import React from "react";
import { AbsoluteFill, Audio, Sequence, staticFile } from "remotion";
import { hasAudio } from "../media";
import { getFormat, timeline } from "../timeline";
import type { FormatId } from "../types";
import { config } from "../video.config";
import { CloseSceneView, FootageSceneView, StatsSceneView } from "./Scenes";

export type LaunchVideoProps = { format: FormatId };

export const LaunchVideo: React.FC<LaunchVideoProps> = ({ format: id }) => {
  const format = getFormat(id);
  return (
    <AbsoluteFill style={{ backgroundColor: config.colors.background }}>
      {timeline.map(({ scene, from, frames }) => (
        <Sequence key={scene.id} name={scene.id} from={from} durationInFrames={frames}>
          {scene.kind === "footage" ? <FootageSceneView scene={scene} format={format} />
            : scene.kind === "stats" ? <StatsSceneView scene={scene} format={format} />
            : <CloseSceneView scene={scene} format={format} />}
        </Sequence>
      ))}
      {config.audio && hasAudio(config.audio.file)
        ? <Audio src={staticFile(`audio/${config.audio.file}`)} volume={config.audio.volume} />
        : null}
    </AbsoluteFill>
  );
};
