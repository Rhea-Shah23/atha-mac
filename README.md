# Atha

A macOS menu bar app that reads incoming notification banners, works out what you are doing right now,
and hides the ones that are not worth an interruption, keeping them in a digest you read later.

Personal tool, built and tested on macOS 26.6 (Apple Silicon). Requires macOS 14+ and the Swift 5.9+
toolchain (Xcode). Everything runs on your Mac; the default classifier is a local model through Ollama.

## How it decides

For every banner, in this order:

1. **Paused** (indefinitely or for an hour): show everything.
2. **Never held:** security and 2FA codes and sign-in alerts, phone and FaceTime calls, calendar events
   starting soon, your VIP senders and keywords, and apps you set to *always show*. These beat everything,
   including presenting.
3. **Apps set to *always hold*.**
4. **macOS Focus is on:** whatever your Focus let through is shown.
5. **Presenting or screen sharing** (display mirroring, slide shows, a meeting app's sharing window):
   hold, without asking the model, because your screen is visible to others.
6. **Classifier:** rates importance 0-10 (with +1 if the notification relates to what you are doing).
   It is shown if importance meets a threshold that rises with your focus:

   | Situation | Importance needed (editable) |
   |---|---|
   | Focus score below 0.3 | 3 |
   | Focus score 0.3 to 0.7 | 6 |
   | Focus score above 0.7 | 8 |
   | Meeting or presenting | 9 |
   | Leisure or idle | 3 (only junk is held) |

Anything that goes wrong (classifier error, invalid answer, no decision within **2 seconds**, a banner
format Atha cannot read) means **show**. A banner that updates in place keeps its decision for 30 seconds.

### Modes

- **Shadow** (the default on first launch): decides and logs every banner, hides nothing. Use it for a
  few days and mark decisions right or wrong in the Review window.
- **Active:** held banners are closed and kept in the digest.
- **Paused:** shows everything.

The menu bar icon is a tray that shows the mode (outline = shadow, filled = active, full = active and
holding something, arrow up = paused, warning triangle = something is wrong), next to your current state
and focus score.

### Focus states

Every 2 seconds Atha samples on-device signals and produces a state and a focus score (0 free to 1 deep):

- **DEEP_FOCUS** (editors, terminals, docs, papers), **MEETING_OR_PRESENTING**, **COMMUNICATING**
  (Slack, Messages, Mail, Discord), **LEISURE** (video, feeds, shopping, games), **IDLE** (no input for
  3 minutes), and **NEUTRAL** for apps or sites that are not categorized.
- Signals: frontmost app and its category, the active browser tab's domain, typing/scrolling/clicking
  timing (never which keys), app and tab switching, meeting apps, microphone and camera use, screen
  sharing, mirroring, presentation mode, fullscreen video, calendar meetings and focus blocks, macOS Focus.
- The formula and every weight are in `Sources/AthaCore/Focus/FocusScoring.swift`. The score is smoothed,
  builds over about 10 minutes of sustained focus, and a state must hold 20 seconds before it changes.
- Overrides in the menu bar: **Focus 30/60/90 min** and **Free 30 min**. They beat the estimate and expire
  on their own.
- Click **Why?** in the menu bar panel to see the signals behind the current score, or open **Signals**
  for a live timeline.

## Privacy

- Activity detection is entirely local. The only network use is the optional labeling of unknown domains,
  through the classifier provider you chose.
- Browser tabs are reduced to their domain (`docs.google.com`) the moment they are read. Full addresses,
  page titles and page content are never stored or logged, and private/incognito windows are ignored.
- Logs (`~/Library/Logs/Atha`) hold counts, timings and decisions only: never notification text, window
  titles, URLs or keystrokes. Notification text lives only in the local database, for the Review window
  and the digest, and is deleted after 7 days (configurable). Weekly stats keep daily counts only.
- With the Anthropic provider, notification text and context (frontmost app, state, tab category) go to
  Anthropic. Screenshots are off by default and only ever sent remotely if you allow it separately.

## Setup

1. Install the local model:
   ```sh
   brew install ollama && brew services start ollama
   ollama pull llama3.2:3b
   ```
2. Build, sign, install to `~/Applications/Atha.app`, and launch:
   ```sh
   scripts/build.sh
   ```
   It signs with your Apple Development identity if you have one (else Developer ID, else any valid
   identity, else ad hoc) using the bundle id `com.atha.mac`, so permissions survive rebuilds. Override with
   `ATHA_SIGN_IDENTITY="<name or SHA-1>"`, or the install path with `ATHA_APP=...`.
3. The **setup checklist** opens on first launch and checks everything live:
   - **Accessibility** (required): reads and hides banners.
   - **Notifications**: delivers the digest and released items.
   - **Calendar**, **macOS Focus status**: meeting, focus-block and Focus signals.
   - **Automation for each browser** you use: reads the active tab's domain.
   - **Screen Recording**: only if you turn on screenshots.
   - **Classifier** reachable, and **Open at login**.

   It re-checks on every launch and reopens if something required is missing or a permission you granted
   was turned off. Reopen it from Settings > General > Show setup checklist.

**Open at login** (Settings > General) registers a launch agent that also restarts Atha if it crashes.
Quitting from the menu stays quit.

## Daily use

The menu bar panel has the mode switch, your state and score with **Why?**, the overrides, and:

- **Pause for 1 hour** (`⌃⌥⌘P` anywhere) and **Release all held** (`⌃⌥⌘R`).
- **Review decisions:** every decision with the notification, context, state, score, threshold and reason.
  Mark each right or wrong. Your marks become examples for the classifier (same app and recent ones first),
  and the Review window shows which examples each decision used. Once there are enough marks it suggests
  threshold changes ("You marked 6 holds wrong in Deep focus. Lower the threshold to 7?"); nothing changes
  unless you click Apply.
- **Digest:** held notifications grouped by app and sender, ranked by importance, with a summary of what
  needs a decision, what is informational and what can be ignored. **Open** opens the original app
  (or iPhone Mirroring for notifications forwarded from your iPhone). Delivered as a notification at the
  times you choose (default 12:00 and 17:00), as a morning brief (08:30), and when a meeting ends.
- **Signals:** live timeline of the score and raw signals.
- **Weekly stats:** banners seen, held vs shown, decisions marked wrong, holds you agreed with,
  estimated interruptions avoided, time to dismissal. Export as JSON.

Settings has tabs for General (mode, presenting, digest times, history, startup), Classifier (provider,
model, key, timeout, screenshots), Rules (never-hold categories, per-app rules, VIPs, keywords),
Activity (browser and calendar sources, focus/leisure domains, app categories) and Thresholds.

## Switching providers

Settings > Classifier:
- **Local (Ollama)**, default: set URL and model. For screenshots use a vision model such as `gemma3:4b`.
- **Anthropic** (`claude-haiku-5-5`): paste a key and **Save to Keychain**. For development, an exported
  `ANTHROPIC_API_KEY` is passed to the app when it is launched by `scripts/build.sh` without the login item.

**Check connection** runs one sample classification and shows its latency.

## Files

| What | Where |
|---|---|
| App | `~/Applications/Atha.app` |
| Debug log (structure, counts, timings) | `~/Library/Logs/Atha/atha.log` |
| Decision log (JSON lines, no content) | `~/Library/Logs/Atha/decisions.jsonl` |
| Database | `~/Library/Application Support/Atha/atha.sqlite` |
| Settings | `defaults read com.atha.mac` |

## Developer mode

`scripts/build.sh --dev` (or `defaults write com.atha.mac developerMode -bool true`) adds a Developer menu
(simulated banners, pretend meeting/presenting) and debug commands that tests can post from a terminal.
`--no-dev` turns it off. With developer mode on, `defaults write com.atha.mac captureFixtures -bool true`
saves a redacted AX snapshot of every live banner to `~/Library/Application Support/Atha/Fixtures` for new
test fixtures (review before committing).

## Known limitations

- Atha relies on Notification Center's private Accessibility tree (see `Spike/FINDINGS.md`). Unknown
  formats are shown and, if they keep coming, flagged in the menu bar.
- A held banner is visible for the time the classifier takes (about 1 second locally).
- Stacked banners only offer "Clear All", which also clears that app's earlier items from Notification
  Center history (Atha has its own record of them).
- When one app sends banners faster than about 1 per second, macOS shows only the newest; Atha never sees
  the others.
- Browser tabs are verified on Chrome only. Safari has no scripting property for private windows, so every
  Safari window is treated as private (ignored) until a reliable check is added. Arc, Brave and Comet use
  the same code paths but were not tested.
- A cold local model takes ~2.5 s to load, past the 2 s budget; Atha keeps it warm (every 30 min and on wake).
- The local 3B model is noisy; your right/wrong marks matter.

## Tests

```sh
scripts/test.sh                         # unit tests
ATHA_LIVE_TESTS=1 swift test            # also hit the real Ollama/Anthropic providers
```
