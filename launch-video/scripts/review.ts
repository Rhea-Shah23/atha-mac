// Self-review numbers from the story itself: shot lengths and caption word counts.
// Run: node scripts/review.ts
import { CAMERA, CAPTIONS, T, TOTAL } from "../src/story.ts";

for (const [format, keys] of Object.entries(CAMERA)) {
  const cuts = [...keys.map((k) => k.t), T.endStart, T.endStart + 1.3, TOTAL].sort((a, b) => a - b);
  const lens = cuts.slice(1).map((t, i) => +(t - cuts[i]).toFixed(2)).filter((x) => x > 0);
  const sorted = [...lens].sort((a, b) => a - b);
  const median = sorted[Math.floor(sorted.length / 2)];
  console.log(`${format}: ${lens.length} shots, median ${median.toFixed(2)} s, longest ${Math.max(...lens).toFixed(2)} s ${median < 2.5 ? "PASS" : "FAIL"}`);
}
for (const c of CAPTIONS) {
  const words = c.text.split(/\s+/).length;
  console.log(`caption "${c.text}": ${words} words ${words <= 6 ? "PASS" : "FAIL"}`);
}
