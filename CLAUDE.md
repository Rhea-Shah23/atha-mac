# Atha: notes for Claude

macOS 14+ menu bar app (SwiftUI `MenuBarExtra` window style, `LSUIElement`). It reads notification banners
through Accessibility, estimates what the user is doing (focus state + score), decides SHOW/HOLD, and in
Active mode closes held banners and keeps them in a SQLite-backed digest. Shadow mode (the default) decides
and logs but never closes anything.

## Commands

```sh
scripts/build.sh              # release build, sign (com.atha.mac), install ~/Applications/Atha.app, relaunch
scripts/build.sh --no-launch  # build, sign and install only
scripts/build.sh --dev        # turn developer mode on (persistent default); --no-dev turns it off
scripts/test.sh               # swift test (AthaCore unit tests)
ATHA_LIVE_TESTS=1 swift test --filter Live   # real Ollama / Anthropic calls, calibration printouts
tail -f ~/Library/Logs/Atha/atha.log          # detections, focus state changes, decisions, latencies (no content)
sqlite3 ~/Library/Application\ Support/Atha/atha.sqlite   # notifications, decisions, feedback, daily_stats
launchctl print gui/$(id -u)/com.atha.mac.agent           # login item / crash relaunch state
```

Always launch through `scripts/build.sh`. If the login item is on, the script restarts Atha through
`launchctl kickstart -k` so crash relaunch keeps working. Running the binary from a terminal makes TCC
attribute permissions to the terminal. Do not change the bundle id or signing identity, or Accessibility
has to be granted again.

Developer mode (`--dev`) enables debug commands posted as distributed notifications
(`com.atha.mac.debug`, object = command): `state`, `setup`, `browser-read`, `capture-history`,
`probe-timing`, `sampler-stop/start`, `monitor-stop/start`, `login-on/off/status`, `close-windows`, `quit`,
and for README images `demo-seed`, `demo-focus`, `render-screenshots` (only with `demoDatabasePath` set).

README screenshots: `scripts/readme-screenshots.sh` points Atha at a throwaway demo database (made-up data,
`DemoData.swift`; banner monitoring is off while it is active), renders the app's own windows offscreen,
frames them with `scripts/compose-readme-images.swift`, and restores the normal setup. Never render from
the real database, and look at every image before committing: the repo is public.
Output goes to `~/Library/Logs/Atha/debug.txt` (structure and booleans only). A tiny poster:
`swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("com.atha.mac.debug"), object: "state", userInfo: nil, deliverImmediately: true)'`.

## Layout

`Sources/AthaCore/` is pure and testable (no AX/AppKit). `Sources/Atha/` holds system access and UI.

- **Banners**: `AXNode.swift` (snapshot tree, `BannerScanner`: finds banners, detects the open NC panel,
  picks Close or, for stacks, Clear All), `NotificationParser.swift` (source app from the AX description,
  invisible marks stripped, `fromIPhone`), `Fixtures.swift` (redacted fixture capture), app side
  `BannerMonitor.swift` (AXObserver + adaptive poll, dedup by id + content for in-place updates).
- **Decision**: `BannerProcessor.swift` (parse -> context -> decide under a 2 s deadline -> dismiss only in
  Active -> record; update-in-place reuse), `DecisionPipeline.swift` (order: paused, protected/VIP/keywords,
  per-app rules, macOS Focus, presenting fast path, classifier vs threshold), `ProtectionRules.swift`,
  `RuleEngine.swift`, `Classifier.swift` (prompt with importance scale and calibration examples),
  `ClassifierOutputParser.swift`, `Providers.swift`, `HealthTracker.swift`.
- **Focus engine**: `Focus/FocusModels.swift` (`ActivitySample`, `FocusEstimate`, states),
  `Focus/FocusScoring.swift` (the formula, every weight documented: change weights only here),
  `Focus/FocusEngine.swift` (EMA, ramp, switching, hysteresis, overrides), `Focus/Thresholds.swift`,
  `Focus/Categorizer.swift` (app/domain categories, URL -> host reduction, `DomainLabeler` 30-day cache).
  App side `Probes/ActivitySampler.swift` (2 s sampling, pauses when the screen sleeps),
  `Probes/BrowserProbe.swift` (AppleScript per browser), `Probes/SafariPrivacy.swift`,
  `Probes/CalendarProbe.swift`, `Probes/MacFocusProbe.swift`, `ContextDetector.swift`.
- **Learning**: `Feedback.swift` (few-shot example selection, reviews as target importances,
  `ThresholdAdvisor` suggestions).
- **Digest**: `Digest.swift` (schedule, thread grouping, three-bucket summary with importance guardrails).
- **Stats**: `Stats.swift` (`StatsSummary`, daily aggregates, JSON export).
- **Storage**: `Store.swift` (sqlite3, append-only `migrations` keyed by `PRAGMA user_version`; never edit a
  shipped migration), `Settings.swift`, `Log.swift`.
- **App**: `AppModel.swift` (orchestration), `AthaApp.swift` (menu bar panel), `ReviewView`, `DigestView`,
  `SignalsView`, `StatsView`, `SettingsView`, `OnboardingView` (setup checker), `LoginItem.swift`
  (SMAppService agent, single instance), `HotKeys.swift`, `DebugHooks.swift`, `FixtureCapture.swift`.
- **Tests**: `Tests/AthaCoreTests/`, with redacted real-banner fixtures in `Fixtures/`.

## Invariants

- Fail open: any error, the 2 s deadline, invalid model output or an unknown banner format means SHOW.
- Shadow mode never dismisses. Never act while the Notification Center panel is open.
- Protected categories, VIPs, keywords and always-show apps beat everything, including presenting.
- Privacy: browser URLs become a host in `Categorizer.domain` and nowhere else; no URL, page or window
  title, or keystroke is ever stored or logged; private windows (and Safari windows, until verified) are
  ignored; logs never contain notification text. Activity detection makes no network calls except domain
  labeling through the chosen provider.
- Never change thresholds automatically; suggestions need a click.
- Ignore banners whose source app is "Atha" (its own digest and released items).
- New fixtures must go through `FixtureRedactor` and be reviewed; alias uncommon app names (public repo).
- Keep system calls in `Sources/Atha` and logic in `AthaCore`, with tests for new rules or heuristics.

## Launch video

`launch-video/` is a separate Remotion (React, TypeScript) project for the X launch video, a fully rendered
animation ("Try to interrupt me"), no footage. Decisions and the truth mapping: `launch-video/NOTES.md`; post
copy: `launch-video/POST.md`.

```sh
cd launch-video && npm install
npm run dev                    # generate the soundtrack, then Remotion Studio preview
npm run check                  # typecheck
scripts/render.sh              # out/atha-launch-16x9.mp4, out/atha-launch-9x16.mp4, out/thumbnail.png + ffprobe/loudness report
scripts/render.sh 16x9         # one format only
scripts/review.sh 16x9         # contact sheet (every 0.5 s), captions at 390 px, loop check, shot lengths -> out/review/
```

- The whole story is data in `src/story.ts` (messages, decisions, camera keys per format, cursor, captions,
  sound cues). It has no imports so `scripts/make-audio.ts` (plain Node with type stripping) reads the same
  timeline. Components in `src/world/` are pure functions of time.
- Sound is synthesized and loudness-normalized by `scripts/make-audio.ts` into `public/audio/` (git-ignored,
  regenerated on every render). `out/` is git-ignored too.
- Only depict real behavior (see NOTES.md): held banners close after about a second, the menu bar format
  "Focus .8 · 6", thresholds 8+ in deep focus and 3+ on a break, the 20 s state switch, real digest strings.
  No real brand names or logos. Keep counts consistent and keep the last frame equal to frame 0.
