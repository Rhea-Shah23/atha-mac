<div align="center">

<img src="docs/assets/logo.png" width="112" alt="Atha logo">

# Atha

**Notifications that wait for the right moment.**

Atha is a macOS menu bar app that reads your notification banners, works out what you're doing right now,
shows what matters, and quietly holds the rest for a digest you read later. On-device by default.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)
![Local AI](https://img.shields.io/badge/AI-local%20by%20default-7C5CFA)
![Privacy](https://img.shields.io/badge/privacy-no%20content%20in%20logs-2EA44F)
![Tests](https://img.shields.io/badge/tests-118%20passing-2EA44F)

[Features](#features) ·
[How it works](#how-it-works) ·
[Quick start](#quick-start) ·
[Using Atha](#using-atha) ·
[Privacy](#privacy) ·
[FAQ](#faq) ·
[Development](#development)

<br>

<img src="docs/assets/hero.png" alt="Atha's menu bar panel showing Deep focus 0.90 next to the digest window" width="100%">

</div>

<br>

> [!NOTE]
> Every screenshot in this README uses made-up demo data rendered by the app itself.

## Features

- 🧠 **Knows what you're doing.** A focus engine reads on-device signals (frontmost app, browser tab
  domain, typing rhythm, app switching, meetings, mic and camera, screen sharing, calendar) and turns them
  into a state and a 0–1 focus score.
- 🎚️ **A threshold that rises with focus.** A direct question gets through when you're idle and waits when
  you're deep in code. Meetings are strictest; leisure lets nearly everything through.
- 🛡️ **Never hides what matters.** 2FA codes, calls, calendar events starting soon, VIPs and your keywords
  always show, even while you present.
- 👀 **Shadow mode first.** Atha starts by deciding and logging without hiding anything, so you can check its
  judgment before trusting it.
- 📬 **A digest worth reading.** Held notifications are grouped by sender, ranked by importance, and summed up
  as *needs a decision / informational / can ignore*, delivered at the times you choose and when meetings end.
- 📈 **Learns from you.** Mark decisions right or wrong. Your marks become examples for the model, and
  Atha suggests threshold changes. It never changes them on its own.
- 🔒 **Private by design.** A local model through Ollama by default. Browser tabs are reduced to a domain,
  private windows are ignored, and logs never contain notification text.
- 🧯 **Fails open.** Any error, an unrecognized banner, or no decision within 2 seconds means the notification
  is shown.

## How it works

Every banner goes through the same checks, in order:

```mermaid
flowchart LR
    B([Banner appears]) --> P{Paused?}
    P -- yes --> S[Show]
    P -- no --> R{"Code, call, calendar,<br/>VIP, keyword,<br/>always-show app?"}
    R -- yes --> S
    R -- no --> H{Always-hold app?}
    H -- yes --> X[Hold]
    H -- no --> F{macOS Focus on?}
    F -- yes --> S
    F -- no --> Pr{"Presenting or<br/>screen sharing?"}
    Pr -- yes --> X
    Pr -- no --> L["Local model rates<br/>importance 0–10"]
    L --> T{"Importance ≥<br/>focus threshold?"}
    T -- yes --> S
    T -- no --> X
    L -. "error or >2 s" .-> S
    X --> D[(Digest)]
```

The threshold depends on what you're doing:

| You are… | Example | Importance needed to show |
|---|---|:---:|
| Free (focus score < 0.3) | just switched apps, browsing | **3+** |
| Working (0.3–0.7) | a few minutes into a task | **6+** |
| Deep in it (> 0.7) | 10 minutes of steady typing in your editor | **8+** |
| In a meeting or presenting | Zoom, Meet, Teams, slide show | **9+** |
| On a break | YouTube, feeds, idle | **3+** (only junk is held) |

<table>
<tr>
<td width="40%" valign="top">

<img src="docs/assets/menu-panel.png" alt="Menu bar panel with the focus score and its signals">

</td>
<td valign="top">

### The menu bar panel

The tray icon shows the mode and the text shows your state and score, like **Focus .9**.

Click it for the mode switch (**Shadow · Active · Paused**), your current state with a **Why?** breakdown of
every signal behind the score, quick overrides (**Focus for 30/60/90 min**, **I'm free 30m**), and shortcuts
to everything else.

| Icon | Meaning |
|---|---|
| Outline tray | Shadow: deciding, hiding nothing |
| Filled tray | Active |
| Full tray | Active, holding notifications |
| Tray with arrow | Paused |
| Warning triangle | Something needs your attention |

</td>
</tr>
</table>

## Quick start

> **Requirements:** macOS 14 or later, Xcode (for the Swift toolchain), and [Homebrew](https://brew.sh).

**1. Install the local model**

```sh
brew install ollama && brew services start ollama
ollama pull llama3.2:3b
```

**2. Build, sign and launch**

```sh
git clone https://github.com/Rhea-Shah23/atha-mac.git
cd atha-mac
scripts/build.sh
```

This builds Atha, signs it with a stable identity so permissions survive rebuilds, installs it to
`~/Applications/Atha.app`, and starts it.

**3. Follow the setup checklist**

It opens on first launch and checks each permission live:

| Permission | Why | Required |
|---|---|:---:|
| Accessibility | Read and hide notification banners | ✅ |
| Notifications | Deliver the digest and released items | Recommended |
| Calendar | Detect meetings and focus blocks | Optional |
| macOS Focus status | Respect your Focus modes | Optional |
| Automation (per browser) | Read the active tab's *domain* | Optional |
| Screen Recording | Only for the optional screenshot context | Optional |

Turn on **Open at login** in the checklist or in Settings. Atha then starts with your Mac and restarts itself
if it ever crashes.

## Using Atha

### Your first week

1. **Days 1–3: Shadow mode.** Use your Mac normally. Once a day, open **Review**, filter
   *Not reviewed*, and mark decisions right or wrong.
   When a banner shows that should have waited, press <kbd>⌃⌥⌘W</kbd> right away, or mark it ✗ under
   **Recent** in the menu bar panel.
2. **Check Stats.** When you agree with most holds (around 85%) and nothing important was ever held, switch to
   **Active**.
3. **Read the digest** at lunch and at the end of the day, and accept threshold suggestions that match your
   sense of things.

### Review: calibrate Atha's judgment

Every decision with its notification, context, state, score, threshold and reason. Your marks teach the
classifier, and after enough of them Atha suggests threshold changes. It only changes when you click
**Apply**.

<img src="docs/assets/review.png" alt="Review window with a threshold suggestion and a decision's details">

### Digest: everything that waited

Held notifications grouped by app and sender, ranked by importance, with a summary of what needs a decision.
**Open** jumps to the original app (or iPhone Mirroring for notifications forwarded from your iPhone).
**Release** sends one back as a normal notification.

<img src="docs/assets/digest.png" alt="Digest window with a needs-a-decision summary">

<table>
<tr>
<td width="50%" valign="top">

### Signals

A live timeline of the focus score and the raw signals behind it.

<img src="docs/assets/signals.png" alt="Signals window with the focus score timeline">

</td>
<td width="50%" valign="top">

### Weekly stats

Banners seen, held vs shown, decisions marked wrong, holds you agreed with, interruptions avoided, and time
to dismissal. Export as JSON.

<img src="docs/assets/stats.png" alt="Weekly stats window">

</td>
</tr>
</table>

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>P</kbd> | Pause for 1 hour, or resume |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>R</kbd> | Release everything held |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>W</kbd> | "That last one was wrong": marks the latest shown notification wrong and, in Active mode, hides it into the digest if it's still on screen |

These work from any app.

## Configuration

Everything is in **Settings**, which opens from the menu bar panel:

| Tab | What you can change |
|---|---|
| **General** | Mode, digest times (default 12:00 and 17:00, morning brief at 08:30), history retention (7 days), open at login |
| **Classifier** | Local Ollama model or the Anthropic API, timeout, optional screenshots |
| **Rules** | Never-hold categories, per-app *always show / let Atha decide / always hold*, VIPs, keywords |
| **Activity** | Browser and calendar sources, focus and leisure domains, app categories |
| **Thresholds** | Importance needed per focus band, and the score cutoffs |

<details>
<summary><b>Switching to the Anthropic API</b></summary>

<br>

In **Settings > Classifier**, choose *Anthropic API* (default model `claude-haiku-5-5`), paste your key and
click **Save to Keychain**. Notification text and context (frontmost app, state, tab category) are then sent
to Anthropic. Screenshots are only sent if you turn on a separate opt-in. **Check connection** runs a sample
classification and shows its latency.

</details>

<details>
<summary><b>Tuning the focus score</b></summary>

<br>

The formula lives in one file, [`FocusScoring.swift`](Sources/AthaCore/Focus/FocusScoring.swift), with every
weight explained. In short: the category of what's on screen deepens over about 10 minutes, typing adds,
rapid switching and passive scrolling subtract, and a calendar focus block or a macOS Focus add a little.
The score is smoothed, and a state has to hold for 20 seconds before it changes.

</details>

<img src="docs/assets/thresholds.png" alt="Threshold settings" width="60%">

## Privacy

Atha is built to be trusted with everything that pops up on your screen.

| | |
|---|---|
| **Where decisions happen** | On your Mac, with a local model through Ollama, unless you choose the Anthropic API |
| **Activity signals** | Collected on-device. The only network use is optional domain labeling through the provider you chose |
| **Browser tabs** | Reduced to the domain (`docs.google.com`) the moment they're read. Full URLs, titles and page content are never stored. Private and incognito windows are ignored |
| **Typing** | Only *when* you typed, from system event timestamps. Never which keys |
| **Logs** | Counts, timings and decisions only. Never notification text, window titles, URLs or keystrokes |
| **Notification text** | Kept in a local database for the Review window and digest, deleted after 7 days (configurable) |
| **Stats** | Daily counts and timings only |

## FAQ

<details>
<summary><b>Does Atha keep running when I close Terminal?</b></summary>

<br>

Yes. It's a normal app in `~/Applications`, managed by macOS. With *Open at login* on, it starts when you log
in and restarts within seconds if it crashes. **Quit** in the menu keeps it quit until your next login.

</details>

<details>
<summary><b>Why was a notification hidden?</b></summary>

<br>

Open **Review** and select it. You'll see the importance the model gave it, the threshold at the time, your
state and score, and the reason. If it was wrong, mark it ✗: that teaches Atha, and enough similar marks lead
to a threshold suggestion. Anything held is in the **Digest**, and <kbd>⌃⌥⌘R</kbd> releases everything.

</details>

<details>
<summary><b>The menu bar shows a warning triangle</b></summary>

<br>

Click it. Atha tells you what's wrong instead of failing silently: Accessibility was turned off, Notification
Center can't be read, banners can't be dismissed, or banners are arriving in a format Atha doesn't recognize.
While there's a problem, notifications are shown, never hidden.

</details>

<details>
<summary><b>Which browsers are supported?</b></summary>

<br>

Chrome is verified. Arc, Brave and Comet use the same code path but haven't been tested yet. Safari has no
reliable way to tell private windows apart, so Atha ignores Safari tabs entirely for now.

</details>

<details>
<summary><b>How do I uninstall it?</b></summary>

<br>

1. Settings > General: turn off **Open at login**, then **Quit**.
2. Delete `~/Applications/Atha.app`, `~/Library/Application Support/Atha` and `~/Library/Logs/Atha`.
3. Run `defaults delete com.atha.mac`.
4. Remove Atha from System Settings > Privacy & Security > Accessibility.

</details>

## Known limitations

- Atha relies on Notification Center's private Accessibility structure (see
  [`Spike/FINDINGS.md`](Spike/FINDINGS.md)). A macOS update can change it. Atha then warns you and shows
  everything.
- A held banner is visible for about a second while the local model decides.
- Stacked banners can only be dismissed with *Clear All*, which also clears that app's earlier items from
  Notification Center (Atha keeps its own record).
- When one app sends banners faster than about one per second, macOS only shows the newest, so Atha never sees
  the others.
- The local 3B model is fast but noisy. Your right/wrong marks make a real difference.

## Development

```sh
scripts/build.sh            # build, sign, install to ~/Applications and relaunch
scripts/test.sh             # unit tests (118)
ATHA_LIVE_TESTS=1 swift test --filter Live   # also call the real Ollama / Anthropic providers
tail -f ~/Library/Logs/Atha/atha.log         # detections, focus changes, decisions, latencies
```

```
Sources/
  AthaCore/      pure, tested logic: banner parsing, decision pipeline, focus engine, digest, stats, storage
  Atha/          the app: Accessibility monitor, activity probes, SwiftUI windows, login item
Tests/
  AthaCoreTests/ unit tests, plus redacted snapshots of real banners in Fixtures/
Spike/           the original feasibility spike and what it found about Notification Center
```

<details>
<summary><b>Developer mode</b></summary>

<br>

`scripts/build.sh --dev` adds a Developer menu (simulated banners, pretend meeting or presenting) and debug
commands that scripts can send to the running app. `--no-dev` turns it off. With developer mode on,
`defaults write com.atha.mac captureFixtures -bool true` saves a redacted snapshot of every live banner as a
new test fixture. The screenshots in this README were rendered the same way, from a separate demo database.

</details>

See [`CLAUDE.md`](CLAUDE.md) for the architecture, invariants and debug commands.

## License

No license has been chosen yet, so all rights are reserved by the author.
