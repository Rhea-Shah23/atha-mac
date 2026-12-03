#!/bin/zsh
# Regenerates the README images from a throwaway demo database (made-up data; real banners are never
# processed while a demo database is active). Restores the normal setup when done.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
WORK="$(mktemp -d)"
post() { swift -e "import Foundation; DistributedNotificationCenter.default().postNotificationName(.init(\"com.atha.mac.debug\"), object: \"$1\", userInfo: nil, deliverImmediately: true)"; }
cleanup() { defaults delete com.atha.mac demoDatabasePath 2>/dev/null || true; scripts/build.sh --no-dev >/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT

defaults write com.atha.mac demoDatabasePath "$WORK/demo.sqlite"
scripts/build.sh --dev >/dev/null
sleep 6
post close-windows; sleep 1
post demo-seed; sleep 2
post demo-focus; sleep 2
post render-screenshots; sleep 25
cat ~/Library/Logs/Atha/debug.txt

swiftc -O scripts/compose-readme-images.swift -o "$WORK/compose"
"$WORK/compose" "$HOME/Library/Application Support/Atha/Screenshots" docs/assets
cd docs/assets
sips -Z 1800 hero.png >/dev/null
for f in review signals stats; do sips -Z 1600 $f.png >/dev/null; done
sips -Z 1300 digest.png >/dev/null; sips -Z 1100 thresholds.png >/dev/null
echo "README images updated in docs/assets. Check them for anything that isn't demo data before committing."
