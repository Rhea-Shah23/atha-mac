# Atha

A macOS menu bar app that reads incoming notification banners, decides from your current context whether
each one deserves your attention, hides the ones that do not, and keeps them in a digest for later.

Personal MVP. Requires macOS 14+ (developed on macOS 26.6), Xcode or the Swift 5.9+ toolchain.

## How it decides

For every banner, in this order:

1. **Paused?** Show everything.
2. **Always-show rules.** VIP senders and keywords (whole-word, case-insensitive, matched on title, subtitle
   and body). A match shows the banner and beats everything below, including presenting.
3. **Fast path, no LLM.** If you are presenting or screen sharing (display mirroring, PowerPoint slide
   show, Keynote playing, a meeting app's sharing window), or in a meeting (Zoom/Teams call windows, a
   Google Meet tab, or a meeting app running with the microphone live), hold.
4. **LLM classifier.** Returns `{"action": "show"|"hold", "importance": 0-10, "reason": "..."}`. The reply is
   validated strictly; any error, timeout or invalid JSON means **SHOW**, so a bug never hides something.

HOLD means the banner is closed immediately and saved to the digest. Typical detect-to-dismiss time is
about 40 ms for rules and fast path, and 0.7 to 1.5 s with the local model.

## Setup

1. **Install a local model** (the default provider):
   ```sh
   brew install ollama && brew services start ollama
   ollama pull llama3.2:3b
   ```
2. **Build, sign and launch:**
   ```sh
   scripts/build.sh
   ```
   This builds a release binary, wraps it in `build/Atha.app` (bundle id `com.atha.mac`), signs it with
   your Apple Development identity if you have one (else Developer ID, else any valid self-signed
   identity, else ad hoc), and launches it. A stable identity and bundle id mean permissions survive
   rebuilds. Override with `ATHA_SIGN_IDENTITY="<name or SHA-1>"`. Options: `--no-launch`, `--debug`.
3. **Grant permissions** in System Settings > Privacy & Security:
   - **Accessibility** (required): lets Atha read and close banners. Atha prompts on first launch and
     starts working within 2 seconds of the grant; no relaunch needed.
   - **Screen Recording** (only if you turn on screenshots): Settings > Screenshots prompts for it.
   - **Notifications** (optional): asked the first time you click **Release**, so released items can be
     re-delivered as an Atha notification.

## Try it

Menu bar icon (bell) > **Simulate Notification**:

- *Low importance* (social like, newsletter, promotion): should be dismissed and appear in the digest with a reason.
- *Urgent keyword*: stays visible (keyword rule).
- *VIP sender*: add a name under Settings > VIP senders first; stays visible.
- *Direct message*: the LLM decides.
- *Demo sequence*: fires several, 2 s apart.

To test the meeting and presenting paths without a real call, use **Debug > Pretend a Meeting Is Active** or
**Pretend I'm Presenting**, then simulate a low-importance notification: it is held without an LLM call.
Real detection also works: open a Google Meet tab, join a Zoom or Teams call, mirror your display, or
start a slide show.

Open the digest with **Open Digest** (⌘D in the menu):
- **Held:** grouped by app, with a one-line LLM summary per group, **Release** per item (or Release All), and 👍/👎.
- **All Decisions:** every SHOW and HOLD with its reason, source and latency, plus 👍/👎.
- **Context:** what Atha currently sees (mode, frontmost app, meeting, displays) and permission status.

Feedback is stored for later personalization; nothing learns from it yet.

## Switching providers

Settings > Classifier:
- **Local (Ollama)**, the default: set the URL and model name. Nothing leaves your Mac. For screenshots,
  use a vision model such as `gemma3:4b`; with a text-only model the screenshot is skipped.
- **Anthropic API** (`claude-haiku-5-5` by default): paste a key and click **Save to Keychain**, or for
  development export `ANTHROPIC_API_KEY` before running `scripts/build.sh` (it is passed to the app).
  Notification text and context (frontmost app, window title) are sent to Anthropic. Screenshots are
  only sent if you also enable "Allow screenshots to be sent to a remote provider".

Click **Test Classifier** to check the provider and see its latency.

## Settings

Provider and model, API key, screenshot toggle (off by default), remote-screenshot opt-in, VIP list,
keyword list (default: `urgent`, `on-call`), retention (default 7 days), pause, "hold everything during
meetings" (on), "treat an external display as presenting" (off: many people use one all day; mirroring
always counts), classifier timeout (default 2.5 s, then SHOW).

## Files

| What | Where |
|---|---|
| Debug log (every detection, context, decision, latency) | `~/Library/Logs/Atha/atha.log` |
| Decision audit log (JSON lines with reason) | `~/Library/Logs/Atha/decisions.jsonl` |
| Database (notifications, decisions, feedback) | `~/Library/Application Support/Atha/atha.sqlite` |
| Settings | `defaults read com.atha.mac` |

## Known limitations

- Relies on Notification Center's private Accessibility tree (see `Spike/FINDINGS.md`). A macOS update
  may change it; unrecognized banners are logged and left visible.
- A held banner is visible for the time the classifier takes (about 1 s locally) before it is closed.
- When one app fires banners faster than about 1/s, macOS shows only the newest. The others go straight to
  Notification Center history, and Atha never sees them.
- Banners posted with `osascript` are attributed to Script Editor; Atha treats their title as the app.
- Atha leaves the Notification Center panel alone while it is open.
- Simultaneous banners queue on the local model, and one may hit the timeout and SHOW.

## Tests

```sh
scripts/test.sh   # or: swift test
```
