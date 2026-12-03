# Atha: notes for Claude

macOS 14+ menu bar app (SwiftUI `MenuBarExtra`, `LSUIElement`) that reads notification banners through
Accessibility, decides SHOW/HOLD from context, closes held ones and keeps them in a SQLite-backed digest.

## Commands

```sh
scripts/build.sh              # release build -> build/Atha.app, codesign (com.atha.mac), relaunch
scripts/build.sh --no-launch  # build + sign only
scripts/build.sh --debug      # debug configuration
scripts/test.sh               # swift test (AthaCore unit tests)
swift build                   # compile check only (the bare binary cannot get permissions; use the .app)
tail -f ~/Library/Logs/Atha/atha.log      # detections, context signals, decisions, latencies
tail -f ~/Library/Logs/Atha/decisions.jsonl
osascript -e 'display notification "body" with title "Slack" subtitle "Priya"'   # real test banner
```

Always launch through `scripts/build.sh` (`open` on the bundle). Running the binary from a terminal makes
TCC attribute permissions to the terminal. Do not change the bundle id or signing identity, or the user
has to re-grant Accessibility.

## Layout

- `Sources/AthaCore/`: pure, testable logic, with no AX or AppKit.
  - `AXNode.swift`: `AXNode` snapshot tree, `BannerScanner` (finds banners, detects the open NC panel).
  - `NotificationParser.swift`: `BannerCandidate` -> `NotificationItem` (source app from the AX description; Script Editor mapping for osascript).
  - `RuleEngine.swift`: VIP and keyword always-show matching (whole word, case-insensitive).
  - `Context.swift`: `RawContextSignals` -> `ContextSnapshot` via `ContextEvaluator` (meeting, sharing, presenting, mode).
  - `Classifier.swift`: `ClassifierProvider` protocol, prompts, JSON schema, `withTimeout`.
  - `Providers.swift`: `OllamaProvider` (`/api/chat`, structured `format`, warm-up, vision check), `AnthropicProvider` (Messages API).
  - `ClassifierOutputParser.swift`: strict validation of `{"action","importance","reason"}`.
  - `DecisionPipeline.swift`: order is paused -> rules -> fast path -> classifier; any failure -> SHOW. Also digest summaries.
  - `Store.swift`: sqlite3 (tables `notifications`, `decisions`, `feedback`), retention purge.
  - `Log.swift`: `~/Library/Logs/Atha/atha.log` and `decisions.jsonl`.
- `Sources/Atha/`: the app.
  - `BannerMonitor.swift`: AXObserver plus a 250 ms poll on `com.apple.notificationcenterui`, snapshots to `AXNode`, dedups by banner id, dismisses with the `Name:Close` action.
  - `ContextDetector.swift`: gathers raw signals (frontmost app and window via AX, watched apps' window titles, CGDisplay mirroring, CoreAudio mic-in-use) and the ScreenCaptureKit window screenshot.
  - `AppModel.swift`: orchestrates banner -> context -> pipeline -> dismiss -> store/log; settings (UserDefaults JSON), release, feedback, summaries, permissions.
  - `AthaApp.swift` (menu), `DigestView.swift`, `SettingsView.swift`, `Support.swift` (Keychain, osascript Simulator).
- `Tests/AthaCoreTests/`: parser, rule ordering (mock provider), context logic, banner parsing fixtures from the spike, store.
- `Spike/`: Step 0 AX feasibility tool and `FINDINGS.md` (the AX tree shapes everything else depends on).

## Invariants

- Never hide on error: unparseable banner, classifier error, timeout or invalid JSON all mean SHOW (leave the banner alone).
- Rules beat the fast path; the fast path never calls the LLM; screenshots are captured lazily only when the classifier runs, only if enabled, and never sent to a remote provider without `allowScreenshotsToRemote`.
- Never act while the Notification Center panel is open (`AXNotificationListItems` present).
- Ignore banners whose source app is "Atha" (re-delivered released items).
- Keep system calls in `Sources/Atha` and the logic they feed in `AthaCore`, so it stays testable. Add tests for new rules or context heuristics.
