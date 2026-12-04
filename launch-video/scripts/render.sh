#!/usr/bin/env bash
# Render the launch video and report what X cares about.
#   scripts/render.sh            16:9 first, then 9:16, then the thumbnail
#   scripts/render.sh 16x9       one format (the thumbnail is always made)
set -euo pipefail
cd "$(dirname "$0")/.."
node scripts/make-audio.ts
mkdir -p out
formats=("$@")
[[ ${#formats[@]} -eq 0 ]] && formats=(16x9 9x16)
for f in "${formats[@]}"; do
  echo "Rendering Launch-$f..."
  npx remotion render src/index.ts "Launch-$f" "out/atha-launch-$f.mp4" --codec=h264 --crf=18 --audio-bitrate=192k --log=error
done
npx remotion still src/index.ts Thumbnail out/thumbnail.png --log=error
echo
fail=0
for f in "${formats[@]}"; do
  file="out/atha-launch-$f.mp4"
  info=$(ffprobe -v error -show_entries stream=codec_type,codec_name,width,height,r_frame_rate:format=duration,size -of compact=p=0:nk=0 "$file")
  lufs=$(ffmpeg -hide_banner -nostats -i "$file" -af ebur128=peak=true -f null - 2>&1 | awk '/Integrated loudness/{f=1} f&&/I:/{print $2; exit}')
  size=$(stat -f %z "$file")
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$file")
  printf "%s  %.1f MB  %.2f s  loudness %s LUFS\n  %s\n" "$file" "$(echo "$size/1048576" | bc -l)" "$dur" "$lufs" "$(echo "$info" | tr '\n' ' ')"
  if (( size >= 512*1048576 )); then echo "  FAIL: over 512 MB"; fail=1; fi
done
echo "out/thumbnail.png"
exit $fail
