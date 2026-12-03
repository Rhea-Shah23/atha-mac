#!/bin/zsh
# Build Atha.app, sign it with a stable identity and bundle id (so macOS permissions survive rebuilds), and launch it.
#   scripts/build.sh              release build, sign, relaunch
#   scripts/build.sh --no-launch  build and sign only
#   scripts/build.sh --debug      debug configuration
#   scripts/build.sh --dev        launch in developer mode (simulate menu, pretend toggles)
# Override the signing identity with ATHA_SIGN_IDENTITY="<name or SHA-1>" (use "-" for ad hoc).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG=release; LAUNCH=1; DEV=0
for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG=debug ;;
    --no-launch) LAUNCH=0 ;;
    --dev) DEV=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

echo "==> swift build ($CONFIG)"
swift build -c "$CONFIG" --product Atha
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Atha"

APP="$ROOT/build/Atha.app"
echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Atha"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Identity: explicit override, else Apple Development, else Developer ID, else any valid self-signed one, else ad hoc.
if [[ -n "${ATHA_SIGN_IDENTITY:-}" ]]; then
  IDENTITY="$ATHA_SIGN_IDENTITY"
else
  IDS="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  IDENTITY="$(echo "$IDS" | grep -m1 '"Apple Development' | awk '{print $2}' || true)"
  [[ -z "$IDENTITY" ]] && IDENTITY="$(echo "$IDS" | grep -m1 '"Developer ID Application' | awk '{print $2}' || true)"
  [[ -z "$IDENTITY" ]] && IDENTITY="$(echo "$IDS" | grep -m1 -E '^ +[0-9]+\)' | awk '{print $2}' || true)"
  [[ -z "$IDENTITY" ]] && IDENTITY="-"
fi
if [[ "$IDENTITY" == "-" ]]; then
  echo "==> signing ad hoc (no identity found). Permissions may need re-granting after each rebuild."
else
  echo "==> signing with $(security find-identity -v -p codesigning | grep "$IDENTITY" | sed -E 's/.*"(.*)"/\1/' | head -1)"
fi
codesign --force --sign "$IDENTITY" --identifier com.atha.mac --timestamp=none "$APP"
codesign --verify --strict "$APP"

[[ "$LAUNCH" == 0 ]] && { echo "==> built $APP"; exit 0; }

echo "==> relaunching"
pkill -x Atha 2>/dev/null && sleep 0.5 || true
ENV_ARGS=()
[[ -n "${ANTHROPIC_API_KEY:-}" ]] && ENV_ARGS+=(--env "ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY")
[[ "$DEV" == 1 ]] && ENV_ARGS+=(--env "ATHA_DEV=1")
open -n "$APP" "${ENV_ARGS[@]}"
echo "==> Atha is running (menu bar). Logs: ~/Library/Logs/Atha/"
