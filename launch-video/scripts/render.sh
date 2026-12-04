#!/usr/bin/env bash
# Render the launch video for X and check it against X's limits.
#   scripts/render.sh              all formats (4x5, 16x9, 1x1) and the thumbnail
#   scripts/render.sh 4x5 16x9     only these formats (the thumbnail is always made)
set -euo pipefail
cd "$(dirname "$0")/.."

node scripts/sync-media.mjs
mkdir -p out
formats=("$@")
[[ ${#formats[@]} -eq 0 ]] && formats=(4x5 16x9 1x1)

for f in "${formats[@]}"; do
  echo "Rendering Launch-$f..."
  npx remotion render src/index.ts "Launch-$f" "out/atha-launch-$f.mp4" --codec=h264 --crf=18 --log=error
done
npx remotion still src/index.ts Thumbnail out/thumbnail.png --frame=0 --log=error

echo
echo "file                         size      length  frame       fps   codec"
fail=0
for f in "${formats[@]}"; do
  file="out/atha-launch-$f.mp4"
  json=$(npx remotion ffprobe -v error -select_streams v:0 \
    -show_entries stream=width,height,r_frame_rate,codec_name,pix_fmt:format=duration,size -of json "$file" 2>/dev/null)
  read -r w h fps codec pix dur size < <(node -e '
    const j = JSON.parse(process.argv[1].slice(process.argv[1].indexOf("{")));
    const s = j.streams[0]; const [n, d] = s.r_frame_rate.split("/").map(Number);
    console.log(s.width, s.height, n / d, s.codec_name, s.pix_fmt, Number(j.format.duration).toFixed(2), j.format.size);' "$json")
  mb=$(node -e "console.log((${size}/1048576).toFixed(1))")
  printf "%-28s %6s MB  %6s s  %4sx%-5s %4s  %s/%s\n" "$file" "$mb" "$dur" "$w" "$h" "$fps" "$codec" "$pix"
  node -e "process.exit(${dur} <= 140 && ${size} < 512*1048576 && '${codec}' === 'h264' && ${fps} === 30 ? 0 : 1)" \
    || { echo "  FAILS X limits (H.264, 30 fps, at most 140 s and under 512 MB)"; fail=1; }
done
echo "out/thumbnail.png (1280x720)"
exit $fail
