<div align="center">

# Atha <img src="docs/assets/logo.png" width="35" alt="Atha logo">

**Notifications that wait for the right moment.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)
![Local AI](https://img.shields.io/badge/AI-local%20by%20default-7C5CFA)

<br>

<img src="docs/assets/hero.png" alt="Atha's menu bar panel showing Deep focus 0.90 next to the digest window" width="100%">

</div>

<br>

Atha is a macOS menu bar app that reads your notification banners, works out what you are doing right now, and
decides whether each one should interrupt you. Banners that matter are shown. The rest are held and collected
into a digest you read when you choose. Decisions are made on your Mac with a local model by default.

## Highlights

- **Knows what you are doing.** A focus engine turns on-device signals (frontmost app, browser tab domain,
  typing rhythm, app switching, meetings, calendar) into a state and a 0 to 1 focus score.
- **A threshold that rises with focus.** A direct question gets through when you are idle and waits while you
  are deep in code.
- **Never hides what matters.** 2FA codes, calls, upcoming calendar events, VIPs and your keywords always show.
- **Shadow mode first.** Atha starts by deciding and logging without hiding anything, so you can check its
  judgment before trusting it.
- **Fails open.** Any error, unrecognized banner or missing decision within 2 seconds means the notification
  is shown.
- **Private.** No notification text in logs, no URLs or keystrokes stored, private browser windows ignored.

## Install

Requires macOS 14 or later, Xcode (for the Swift toolchain) and [Homebrew](https://brew.sh).

```sh
# 1. Local model
brew install ollama && brew services start ollama
ollama pull llama3.2:3b

# 2. Build, sign, install to ~/Applications and launch
git clone https://github.com/Rhea-Shah23/atha-mac.git
cd atha-mac
scripts/build.sh
```

A setup checklist opens on first launch and checks each permission live. Only Accessibility is required.

| Permission | Why | Required |
|---|---|:---:|
| Accessibility | Read and hide notification banners | Yes |
| Notifications | Deliver the digest and released items | Recommended |
| Calendar | Detect meetings and focus blocks | Optional |
| macOS Focus status | Respect your Focus modes | Optional |
| Automation (per browser) | Read the active tab's domain | Optional |
| Screen Recording | Only for the optional screenshot context | Optional |

Turn on **Open at login** in the checklist or in Settings and Atha restarts itself if it ever crashes.

## Usage

Click the menu bar item to switch modes (**Shadow**, **Active**, **Paused**), see your current state with a
**Why?** breakdown of every signal, or start a quick override such as **Focus for 60 min**.

<table>
<tr>
<td width="40%" valign="top">
<img src="docs/assets/menu-panel.png" alt="Menu bar panel with the focus score and its signals">
</td>
<td valign="top">

The icon shows the mode:

| Icon | Meaning |
|---|---|
| Outline tray | Shadow: deciding, hiding nothing |
| Filled tray | Active |
| Full tray | Active, holding notifications |
| Tray with arrow | Paused |
| Warning triangle | Something needs attention |

</td>
</tr>
</table>

**Your first week**

1. **Days 1 to 3, Shadow mode.** Use your Mac normally. Once a day, open **Review** and mark decisions right or
   wrong. If a banner shows that should have waited, press <kbd>⌃⌥⌘W</kbd>.
2. **Check Stats.** When you agree with most holds (around 85%) and nothing important was held, switch to
   **Active**.
3. **Read the digest** at lunch and at the end of the day, and accept threshold suggestions that match your
   sense of things.

### Review

Every decision with its notification, context, state, score, threshold and reason. Your marks become examples
for the model, and after enough of them Atha suggests threshold changes. Nothing changes until you click
**Apply**.

<img src="docs/assets/review.png" alt="Review window with a threshold suggestion and a decision's details">

### Digest

Held notifications grouped by app and sender, ranked by importance, with a short summary of what needs a
decision. **Open** jumps to the original app. **Release** sends one back as a normal notification.

<img src="docs/assets/digest.png" alt="Digest window with a needs-a-decision summary">

<table>
<tr>
<td width="50%" valign="top">

### Signals

A live timeline of the focus score and the raw signals behind it.

<img src="docs/assets/signals.png" alt="Signals window with the focus score timeline">

</td>
<td width="50%" valign="top">

### Stats

Banners seen, held versus shown, decisions marked wrong, and interruptions avoided. Export as JSON.

<img src="docs/assets/stats.png" alt="Weekly stats window">

</td>
</tr>
</table>

### Keyboard shortcuts

These work from any app.

| Shortcut | Action |
|---|---|
| <kbd>⌃⌥⌘P</kbd> | Pause for 1 hour, or resume |
| <kbd>⌃⌥⌘R</kbd> | Release everything held |
| <kbd>⌃⌥⌘W</kbd> | Mark the last shown notification wrong and, in Active mode, hide it into the digest if still on screen |

## How it works

Each banner goes through these checks in order, and the first match decides:

1. Paused: show.
2. Codes, calls, calendar events, VIPs, keywords and always-show apps: show.
3. Always-hold apps: hold.
4. macOS Focus on: show.
5. Presenting or screen sharing: hold.
6. Otherwise a local model rates importance from 0 to 10, and Atha compares it to the threshold for your
   current state.

| You are | Example | Importance needed to show |
|---|---|:---:|
| Free (score below 0.3) | just switched apps, browsing | 3+ |
| Working (0.3 to 0.7) | a few minutes into a task | 6+ |
| Deep in it (above 0.7) | 10 minutes of steady typing in your editor | 8+ |
| In a meeting or presenting | Zoom, Meet, Teams, slide show | 9+ |
| On a break | YouTube, feeds, idle | 3+ |

The score formula lives in one file, [`FocusScoring.swift`](Sources/AthaCore/Focus/FocusScoring.swift), with
every weight explained.

## Configuration

Open **Settings** from the menu bar panel.

| Tab | What you can change |
|---|---|
| General | Mode, digest times (default 12:00 and 17:00), history retention (7 days), open at login |
| Classifier | Local Ollama model or the Anthropic API, timeout, optional screenshots |
| Rules | Never-hold categories, per-app rules, VIPs, keywords |
| Activity | Browser and calendar sources, focus and leisure domains, app categories |
| Thresholds | Importance needed per focus band, and the score cutoffs |

<details>
<summary>Using the Anthropic API instead of a local model</summary>

<br>

In **Settings > Classifier**, choose *Anthropic API*, paste your key and click **Save to Keychain**.
Notification text and context (frontmost app, state, tab category) are then sent to Anthropic. Screenshots are
only sent if you turn on a separate opt-in. **Check connection** runs a sample classification and shows its
latency.

</details>

## Privacy

| | |
|---|---|
| Decisions | Made on your Mac with a local model, unless you choose the Anthropic API |
| Activity signals | Collected on-device. The only network use is optional domain labeling through your chosen provider |
| Browser tabs | Reduced to a domain the moment they are read. Full URLs, titles and page content are never stored. Private windows are ignored |
| Typing | Only when you typed, never which keys |
| Logs | Counts, timings and decisions only. Never notification text, window titles, URLs or keystrokes |
| Notification text | Kept in a local database for Review and the digest, deleted after 7 days by default |

## FAQ

<details>
<summary>Why was a notification hidden?</summary>

<br>

Open **Review** and select it to see the importance the model gave it, the threshold at the time, your state
and score, and the reason. If it was wrong, mark it as wrong. Anything held is in the **Digest**, and
<kbd>⌃⌥⌘R</kbd> releases everything.

</details>

<details>
<summary>The menu bar shows a warning triangle</summary>

<br>

Click it. Atha says what is wrong: Accessibility was turned off, Notification Center cannot be read, banners
cannot be dismissed, or banners are arriving in an unrecognized format. While there is a problem,
notifications are shown, never hidden.

</details>

<details>
<summary>Which browsers are supported?</summary>

<br>

Chrome is verified. Arc, Brave and Comet use the same code path but are untested. Safari has no reliable way
to tell private windows apart, so Atha ignores Safari tabs for now.

</details>

<details>
<summary>How do I uninstall it?</summary>

<br>

1. In Settings > General, turn off **Open at login**, then **Quit**.
2. Delete `~/Applications/Atha.app`, `~/Library/Application Support/Atha` and `~/Library/Logs/Atha`.
3. Run `defaults delete com.atha.mac`.
4. Remove Atha from System Settings > Privacy & Security > Accessibility.

</details>

## Known limitations

- Atha relies on Notification Center's private Accessibility structure (see
  [`Spike/FINDINGS.md`](Spike/FINDINGS.md)). A macOS update can change it. Atha then warns you and shows
  everything.
- A held banner stays visible for about a second while the model decides.
- Stacked banners can only be dismissed with *Clear All*, which also clears that app's earlier items from
  Notification Center. Atha keeps its own record.
- If one app sends banners faster than about one per second, macOS shows only the newest, so Atha never sees
  the others.
- The local 3B model is fast but noisy. Your right and wrong marks make a real difference.

## Development

```sh
scripts/build.sh                              # build, sign, install and relaunch
scripts/test.sh                               # unit tests
ATHA_LIVE_TESTS=1 swift test --filter Live    # also call the real Ollama and Anthropic providers
tail -f ~/Library/Logs/Atha/atha.log          # detections, focus changes, decisions, latencies
```

```
Sources/AthaCore/   pure, tested logic: banner parsing, decisions, focus engine, digest, stats, storage
Sources/Atha/       the app: Accessibility monitor, activity probes, SwiftUI windows, login item
Tests/              unit tests, plus redacted snapshots of real banners in Fixtures/
Spike/              the original feasibility spike and what it found about Notification Center
```

Always launch through `scripts/build.sh`. It signs with a stable identity so the Accessibility permission
survives rebuilds. `scripts/build.sh --dev` adds a Developer menu with simulated banners and debug commands.

## License

No license has been chosen yet, so all rights are reserved by the author.
