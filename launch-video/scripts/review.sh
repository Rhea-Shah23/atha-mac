#!/usr/bin/env bash
# Visual self-review of a rendered file: a frame every 0.5 s on one contact sheet, captions at phone width
# (390 px), and whether the last frame matches the first (clean loop). Output in out/review/.
#   scripts/review.sh 16x9
set -euo pipefail
cd "$(dirname "$0")/.."
f="${1:-16x9}"
file="out/atha-launch-$f.mp4"
dir="out/review/$f"
rm -rf "${dir:?}" && mkdir -p "$dir/frames"
ffmpeg -v error -i "$file" -vf "fps=2,scale=${2:-384}:-1" "$dir/frames/%03d.png"
ffmpeg -v error -y -pattern_type glob -i "$dir/frames/*.png" -vf "tile=$([[ $f == 16x9 ]] && echo 8x10 || echo 13x6)" "$dir/contact-sheet.png"
# Phone width: every caption moment scaled to 390 px wide.
i=0
for t in 1.0 4.0 7.0 11.0 16.0 23.0 30.0 35.5; do
  ffmpeg -v error -y -ss $t -i "$file" -frames:v 1 -vf "scale=390:-1" "$dir/phone-$i.png"; i=$((i+1))
done
ffmpeg -v error -y -pattern_type glob -i "$dir/phone-*.png" -filter_complex "tile=8x1" "$dir/phone-sheet.png"
# Loop: first and last frame.
n=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$file")
ffmpeg -v error -y -i "$file" -vf "select=eq(n\,0)" -frames:v 1 "$dir/first.png"
ffmpeg -v error -y -i "$file" -vf "select=eq(n\,$((n-1)))" -frames:v 1 "$dir/last.png"
psnr=$(ffmpeg -hide_banner -i "$dir/first.png" -i "$dir/last.png" -lavfi psnr -f null - 2>&1 | grep -o "average:[^ ]*")
echo "$f: $n frames; first vs last frame PSNR $psnr (above 40 dB = clean loop)"
node scripts/review.ts
echo "Sheets in $dir"
