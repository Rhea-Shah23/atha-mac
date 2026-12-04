import React from "react";
import { AbsoluteFill, Composition, Freeze } from "remotion";
import { LaunchVideo } from "./components/LaunchVideo";
import { mediaManifest } from "./media";
import { configWarnings, getFormat, sec, totalFrames } from "./timeline";
import { config } from "./video.config";

for (const w of configWarnings(mediaManifest)) console.warn(`[launch-video] ${w}`);

/** The thumbnail: one frame of a format, scaled to the thumbnail size. */
const Thumbnail: React.FC = () => {
  const f = getFormat(config.thumbnail.format);
  const k = config.thumbnail.width / f.width;
  return (
    <AbsoluteFill>
      <div style={{ width: f.width, height: f.height, transform: `scale(${k})`, transformOrigin: "0 0" }}>
        <Freeze frame={sec(config.thumbnail.atSec)}><LaunchVideo format={f.id} /></Freeze>
      </div>
    </AbsoluteFill>
  );
};

export const Root: React.FC = () => (
  <>
    {config.formats.map((f) => (
      <Composition
        key={f.id}
        id={f.composition}
        component={LaunchVideo}
        durationInFrames={totalFrames}
        fps={config.fps}
        width={f.width}
        height={f.height}
        defaultProps={{ format: f.id }}
      />
    ))}
    {/* Full length, not a <Still>: a one-frame composition would cut the scenes inside the freeze short. */}
    <Composition
      id="Thumbnail"
      component={Thumbnail}
      durationInFrames={totalFrames}
      fps={config.fps}
      width={config.thumbnail.width}
      height={config.thumbnail.height}
    />
  </>
);
