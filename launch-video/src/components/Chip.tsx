import React from "react";
import type { Format } from "../types";
import { config } from "../video.config";
import { fontFamily } from "../theme";

/** Small label in the top-left corner of the footage ("Real screen recording", "2x", "30 s later"). */
export const Chip: React.FC<{ format: Format; children: React.ReactNode; accent?: boolean; dot?: boolean }> = ({ format, children, accent, dot }) => (
  <div
    style={{
      display: "flex", alignItems: "center", gap: format.chipSize * 0.4,
      fontFamily, fontWeight: 700, fontSize: format.chipSize, lineHeight: 1, letterSpacing: 0.2,
      color: accent ? "#0B0B14" : config.colors.text,
      backgroundColor: accent ? config.colors.accent : "rgba(10,10,16,0.82)",
      border: accent ? "none" : "1px solid rgba(255,255,255,0.14)",
      padding: `${format.chipSize * 0.42}px ${format.chipSize * 0.6}px`, borderRadius: 999,
    }}
  >
    {dot ? <span style={{ width: format.chipSize * 0.38, height: format.chipSize * 0.38, borderRadius: "50%", backgroundColor: "#FF5A5F" }} /> : null}
    {children}
  </div>
);
