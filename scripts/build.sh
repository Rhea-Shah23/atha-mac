#!/bin/zsh
# Build Atha.app, sign it with a stable identity and bundle id (so macOS permissions survive rebuilds),
# install it to ~/Applications/Atha.app (a stable path for the login item), and (re)launch it.
#   scripts/build.sh              release build, sign, install, relaunch
#   scripts/build.sh --no-launch  build, sign and install only
#   scripts/build.sh --debug      debug configuration
#   scripts/build.sh --dev        turn developer mode on (simulate menu, debug hooks) and keep it on
#   scripts/build.sh --no-dev     turn developer mode off
# Override the signing identity with ATHA_SIGN_IDENTITY="<name or SHA-1>" ("-" for ad hoc),
# and the install location with ATHA_APP="/path/to/Atha.app".
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG=release; LAUNCH=1
for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG=debug ;;
    --no-launch) LAUNCH=0 ;;
    --dev) defaults write com.atha.mac developerMode -bool true ;;
    --no-dev) defaults delete com.atha.mac developerMode 2>/dev/null || true ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

echo "==> swift build ($CONFIG)"
swift build -c "$CONFIG" --product Atha
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Atha"

APP="${ATHA_APP:-$HOME/Applications/Atha.app}"
STAGE="$ROOT/build/Atha.app"
echo "==> assembling $STAGE"
rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" "$STAGE/Contents/Library/LaunchAgents"
cp "$BIN" "$STAGE/Contents/MacOS/Atha"
cp "$ROOT/Resources/Info.plist" "$STAGE/Contents/Info.plist"
cp "$ROOT/Resources/LaunchAgents/com.atha.mac.agent.plist" "$STAGE/Contents/Library/LaunchAgents/"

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
codesign --force --sign "$IDENTITY" --identifier com.atha.mac --timestamp=none "$STAGE"
codesign --verify --strict "$STAGE"

# Install in place (same path every time) and drop the staging copy so only one Atha.app is registered.
echo "==> installing $APP"
mkdir -p "$(dirname "$APP")"
rsync -a --delete "$STAGE/" "$APP/"
rm -rf "$STAGE"
codesign --verify --strict "$APP"

[[ "$LAUNCH" == 0 ]] && { echo "==> installed $APP"; exit 0; }

echo "==> relaunching"
AGENT="gui/$(id -u)/com.atha.mac.agent"
if launchctl print "$AGENT" >/dev/null 2>&1; then
  # Login item is on: let launchd restart it so crash relaunch keeps working.
  launchctl kickstart -k "$AGENT"
else
  pkill -x Atha 2>/dev/null && sleep 0.5 || true
  ENV_ARGS=()
  [[ -n "${ANTHROPIC_API_KEY:-}" ]] && ENV_ARGS+=(--env "ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY")
  open "$APP" "${ENV_ARGS[@]}"
fi
echo "==> Atha is running (menu bar). Logs: ~/Library/Logs/Atha/"
