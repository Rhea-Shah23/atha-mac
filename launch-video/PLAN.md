# Atha launch video: plan for review

Status: **Approved, with changes (2026-12-04).** Decisions:
- Hook A.
- Call to action: the GitHub repo, https://github.com/Rhea-Shah23/atha-mac, and the handle @rheatshah.
- No Forge 2026 and no user count anywhere in the video or the post.
- Approved: readable staged test messages, the "Real screen recording" and speed chips, the empty-database swap.
- Accent color taken from the logo's indigo.
- Still open: launch date, findings from the 45 interviews (TODO in POST.md).

**Change, 2026-12-04: no screen recording.** You chose not to record, so the video is built without footage:
- The banner shots (held while coding, shown on a break, a VIP getting through) are a **simulated Mac
  desktop** (`src/components/SimDesktop.tsx`) that acts out only what the code does: a held banner is on
  screen for about a second and then removed, a shown banner stays, the menu bar text is the app's own format,
  and "30 s later" on a break the state is Free with the score eased to about .4 (20 s hysteresis, 45 s
  smoothing). These shots carry a "Simulated" label on screen.
- The Digest and "how it works" shots are **Atha's own windows**, rendered by the app from made-up demo data
  (`docs/assets/digest.png`, `menu-panel.png`, from `scripts/readme-screenshots.sh`), labeled
  "Atha's own window · demo data".
- This replaces the "real footage is the proof" rule and the "Real screen recording" chip. The recording
  checklist below is kept in case you want to swap any shot for a real take later: change that clip to
  `kind: "footage"` in `src/video.config.ts`.

Target: a 36 second silent-first video for X, real screen footage as the proof, burned-in captions, cut to
loop back to the hook. Primary format 1080x1350 (4:5), plus 1920x1080 (16:9), and 1080x1080 if it falls out
for free.

## What the video is allowed to claim

Checked against README.md, CLAUDE.md and the source (`DecisionPipeline.swift`, `Thresholds.swift`,
`Categorizer.swift`, `ProtectionRules.swift`, `RuleEngine.swift`, `Context.swift`).

| Claim in the video | Backed by |
|---|---|
| Atha works out what you're doing (coding, a focus tab, a meeting, a break) | Focus engine: frontmost app category, tab domain, typing rhythm, switching, meetings, calendar |
| VS Code counts as focus, YouTube as leisure | Default `appCategories` and `leisureDomains` |
| The bar for showing a notification rises with focus | Thresholds: importance 3+ on a break, 6+ working, 8+ deep, 9+ in a meeting |
| A casual ping waits while you code, and comes through on a break | Same pipeline, different threshold (must be shown in real footage) |
| People you choose, 2FA codes and calls always get through | VIP senders, keywords, protected categories run before everything else |
| Held notifications go to a digest, grouped and ranked | `Digest.swift`, Digest window |
| Runs on your Mac with a local model, by default | Ollama is the default provider. **Only true if you record with Ollama** (see open questions) |
| Browser tabs are reduced to a domain, logs never contain notification text | Privacy invariants in CLAUDE.md |
| 125 students surveyed, 45 interviewed | Your numbers |

Things the video will **not** say: accuracy, time saved, "never misses", "AI that knows you", "open source"
(the repo has no license yet), "free" or "download now" (install is build-from-source today), any user quote.

Two real limitations the footage will show honestly rather than hide:
- A held banner is on screen for about a second before Atha removes it. We keep that second at 1x speed.
- Switching to YouTube takes about 20 seconds to register as a break (the state has to hold). We cut that wait
  and say so with a small "30 s later" chip.

## 1. Hook options (first 2 seconds)

**A. "My Mac can tell when I'm focused."** (recommended)
Visual: real footage, zoomed into the top right of the screen. VS Code with code being typed, the menu bar
reads `Focus .8`. A Slack banner slides in and is gone a second later, and the menu bar ticks to `Focus .8 · 1`.
Why: it is the best shot in the video, it creates the question "wait, where did it go?", and it is literally
what the menu bar shows.

**B. "One ping is enough to lose the thought."**
Visual: same VS Code shot, but the frame freezes for a beat the moment the banner lands on top of the code,
then unfreezes as the banner disappears.
Why: leads with the pain everyone knows. Weaker because the payoff arrives a second later.

**C. "Do Not Disturb is all or nothing. Atha isn't."**
Visual: split screen of two real clips. Left: a casual Slack message vanishes. Right: a message from a VIP
stays.
Why: names the alternative people already use. Busier, and harder to read on a phone in 2 seconds.

## 2. Recommended script (36 s)

No voiceover. Every line is a caption.

| Time | Beat | What you see | On-screen text |
|---|---|---|---|
| 0.0 to 2.0 | Hook | F1, zoomed top right: banner appears over VS Code and is gone; menu bar `Focus .8 · 1` | Headline: **My Mac can tell when I'm focused.** |
| 2.0 to 5.0 | Problem | F1, earlier part: typing in VS Code, slow push in | Every ping pulls you out. Do Not Disturb also hides the ones that matter. |
| 5.0 to 10.0 | Contrast, part 1 | F1 at 1x, full context: zoom on banner, then highlight ring on the menu bar count | Deep in code, a casual Slack message waits. |
| 10.0 to 16.0 | Contrast, part 2 | F2: YouTube playing in Chrome, menu bar `Free .1`, a similar message appears and stays | On a break, the same kind of message comes right through. |
| 16.0 to 21.0 | What matters | F3: back in VS Code at `Focus .8`, message from a VIP appears and stays | People you pick always get through. So do 2FA codes and calls. |
| 21.0 to 26.0 | Digest | F4: open the Digest window, slow scroll over grouped items | Everything that waited is in your digest, grouped and ranked. |
| 26.0 to 30.0 | How it works | F5: click the tray icon, open **Why?**, the signals behind the score | It reads what you're doing, rates each notification, and holds what can wait. Runs on your Mac with a local model. |
| 30.0 to 33.0 | Proof card | Graphics: two stat lines | Built from 125 student surveys and 45 interviews. |
| 33.0 to 36.0 | Close and CTA | Graphics over a blurred still of F1's first frame, blur clears in the last 0.5 s | **Atha. Notifications that wait for the right moment.** github.com/Rhea-Shah23/atha-mac, @rheatshah |
| 36.0 | Loop | The last frame is F1's first frame, so X's auto-loop lands back on the hook | |

## 3. Shot list

Footage files go in `launch-video/footage/`. Anything missing renders as a labeled placeholder.

| # | File | Used in | Final length | Type | What to record |
|---|---|---|---|---|---|
| S1 | `01_hold_vscode.mov` | 0.0 to 2.0 | 2.0 s | Real footage + headline | Same take as S3, trimmed to the banner moment |
| S2 | `01_hold_vscode.mov` | 2.0 to 5.0 | 3.0 s | Real footage + caption | Same take, typing before the banner |
| S3 | `01_hold_vscode.mov` | 5.0 to 10.0 | 5.0 s | Real footage + zoom, ring | Casual Slack DM arrives while you type in VS Code at `Focus .7` or higher; banner disappears |
| S4 | `02_flow_youtube.mov` | 10.0 to 16.0 | 6.0 s | Real footage + zoom, "30 s later" chip | Cmd-Tab to Chrome, YouTube plays, wait for `Free`, similar casual DM arrives and stays |
| S5 | `03_vip_shows.mov` | 16.0 to 21.0 | 5.0 s | Real footage + zoom | Back in VS Code at `Focus .7`+, a DM from your VIP test sender arrives and stays |
| S6 | `04_digest.mov` | 21.0 to 26.0 | 5.0 s | Real footage + slow push | Open the Digest from the menu bar panel, scroll slowly |
| S7 | `05_why_panel.mov` | 26.0 to 30.0 | 4.0 s | Real footage + cursor ring | Click the tray icon, click **Why?**, hold still 3 s |
| S8 | none | 30.0 to 33.0 | 3.0 s | Graphics | Stat card |
| S9 | none | 33.0 to 36.0 | 3.0 s | Graphics over F1 still | Close, link, handle |

Graphics are only used for the hook headline, captions, the stat card, the close card, zoom/highlight rings
and cuts. No banner, menu bar text or window is ever drawn by hand.

Two small labels I'd like to add (approve or veto in the open questions):
- A corner chip on every footage scene: "Real screen recording".
- When a clip runs faster than 1x, an automatic "2x" chip. Banner moments always stay at 1x.

## 4. Recording checklist

### A. Make the Mac safe to film (once)

1. **Start Atha from an empty database** so the Digest and Recent list only contain test messages. Your real
   history is set aside and put back afterwards:
   ```sh
   osascript -e 'quit app "Atha"'
   mkdir -p ~/AthaBackup && mv ~/Library/Application\ Support/Atha/atha.sqlite* ~/AthaBackup/
   scripts/build.sh            # relaunches Atha with a fresh, empty database; settings are kept
   ```
   After recording: quit Atha, delete the new `atha.sqlite*`, move the backup files back, run
   `scripts/build.sh`.
2. **Silence every other source.** System Settings > Notifications: turn off notifications for Messages, Mail,
   Calendar, Discord, WhatsApp, GroupMe and anything else that might fire. Turn off **Allow notifications from
   iPhone** so Slack does not arrive twice.
3. **macOS Focus and Do Not Disturb off.** Atha shows everything while a macOS Focus is on, so the hold shots
   would fail.
4. **No microphone, no meeting apps, no external display.** A live mic while Zoom, Teams or FaceTime is running
   makes Atha think you are in a meeting (threshold 9), and an extended display can count as presenting.
   Record on the built-in display, with Zoom, Teams, FaceTime and Webex quit.
5. **Atha settings:** mode **Active**, classifier **Local (Ollama, llama3.2:3b)**, developer mode off
   (`scripts/build.sh --no-dev`), no warning triangle in the menu bar. Under Rules, add your VIP test sender
   (see B).
6. **Look:** dark mode, plain dark wallpaper, hide desktop icons
   (`defaults write com.apple.finder CreateDesktop false; killall Finder`, undo with `true`), Dock set to
   automatically hide, remove menu bar extras you don't need (Cmd-drag them out), turn off the fast user
   switching name in the menu bar.
7. **Screen recording:** Cmd-Shift-5, **Record Entire Screen**, Options: Microphone **None**, **Show Mouse
   Clicks** on. Record at the built-in display's native resolution (a Retina Mac records around 2880x1800,
   which leaves room to zoom 2x and stay sharp). QuickTime > File > New Screen Recording opens the same
   toolbar.

### B. Test Slack workspace (no real people)

1. Create a free workspace, for example "Atha Demo", with a made-up name.
2. You are signed in on the Mac. Make two made-up teammates you control from your phone or a second browser:
   **Sam Rivera** (casual sender) and **Jordan Lee** (VIP). Default avatars, no real photos.
3. In Atha > Settings > Rules, add `Jordan Lee` as a VIP.
4. Sign the Mac's Slack app out of every real workspace for the session, or quit it and use only the demo
   workspace. Slack preferences: notify on all DMs, banners on.
5. Use **Schedule message** in Slack on the sender's side so messages arrive at a set minute while your hands
   stay on the keyboard.
6. Before the real takes, send one test DM and check `tail -f ~/Library/Logs/Atha/atha.log`: Atha has no
   Slack fixture in its tests yet, so confirm it detects and parses Slack banners. If it doesn't, switch the
   whole shoot to Discord or Messages (both have verified fixtures) and I'll update the captions.

### C. Apps to have ready

- **VS Code**, opened on this public repo (`atha-mac`), one Swift file open, Dark+ theme, font size 20,
  minimap off, terminal panel closed (its prompt shows your username), no account avatar or AI side panels.
- **Chrome**, a new profile called "Demo" (not Incognito or Guest: Atha ignores private windows, so YouTube
  would not register), no bookmarks bar, signed out of Google. Atha needs Automation permission for it.
- **YouTube:** play a Creative Commons video, for example a Blender open movie, so there is nothing
  copyrighted on screen. I'll credit it in the post, or blur the player if you prefer.

### D. The takes

Before F1 and F3, **warm up for 10 minutes**: actually type in VS Code until the menu bar reads `Focus .7` or
higher (the score ramps over 10 minutes). Do not use the "Focus for 30 min" override for these takes, or the
video would be claiming detection that didn't happen.

| Take | Do | Trigger | Success looks like |
|---|---|---|---|
| F1 `01_hold_vscode.mov` | Type for 15 s, keep typing | Sam: "anyone want to grab lunch at 1?" | Banner appears, gone in about a second, menu bar shows `· 1`. Keep typing 5 s, stop |
| F2 `02_flow_youtube.mov` | Cmd-Tab to Chrome, play the video, hands off, wait until the menu bar reads `Free` (about 30 s), keep recording | Sam: "lunch at 1? going to the place on 5th" | Banner appears and stays until macOS dismisses it |
| F3 `03_vip_shows.mov` | Back in VS Code, type until `Focus .7`+ again | Jordan: "Can you hop on a call in 5?" | Banner appears and stays |
| Seed the digest | Keep typing in deep focus | Sam, 2 s apart or more: "who took the charger", "standup notes are up", "lol", "pizza in the kitchen" | All held, count climbs |
| F4 `04_digest.mov` | Click the tray icon, open Digest, scroll slowly, hover a group | none | Grouped, ranked items from the test workspace only |
| F5 `05_why_panel.mov` | Click the tray icon, click **Why?**, hold still 3 s | none | State, score and signal breakdown visible |

Record 3 to 5 takes of F1, F2 and F3. The small local model is noisy: after each take, open Review and check
what Atha decided and why. Only use takes where the footage and the logged decision match, and never edit a
take to look like a decision Atha did not make.

### E. Personal info to check in every take

- Your real name: Slack display name in the demo workspace, macOS menu bar, Chrome profile, VS Code account.
- File paths with your username (terminal prompt, VS Code breadcrumbs outside the repo).
- Any real notification that slips through: discard the take or I blur it.
- Calendar: no event should be running during the shoot; if the **Why?** panel names a calendar event, I blur it.
- The screen recording stop button in the menu bar: I crop or mask it.

I'll add a blur box per clip in the config for anything like this, and in Phase 3 I extract frames from every
scene to check.

## 5. Exact on-screen captions

Hook headline (large, upper third, 0.0 to 2.0 s):
> My Mac can tell when I'm focused.

Captions (lower third, one per beat):
1. 2.0 to 5.0: Every ping pulls you out. Do Not Disturb also hides the ones that matter.
2. 5.0 to 10.0: Deep in code, a casual Slack message waits.
3. 10.0 to 16.0: On a break, the same kind of message comes right through.
4. 16.0 to 21.0: People you pick always get through. So do 2FA codes and calls.
5. 21.0 to 26.0: Everything that waited is in your digest, grouped and ranked.
6. 26.0 to 28.0: It reads what you're doing, rates each notification, and holds what can wait.
7. 28.0 to 30.0: Runs on your Mac with a local model.

Chips (small):
- On S4: "30 s later"
- On footage scenes, if approved: "Real screen recording"

Stat card (30.0 to 33.0 s):
> Built from
> 125 students surveyed
> 45 interviews

Close card (33.0 to 36.0 s):
> **Atha**
> Notifications that wait for the right moment.
> For macOS 14 and later
> github.com/Rhea-Shah23/atha-mac
> @rheatshah

## 6. Build notes for Phase 2 (for reference)

- `launch-video/` Remotion project (React, TypeScript). One config file, `src/video.config.ts`, holds every
  scene: footage file, trim in/out, speed, zoom/pan keyframes, highlight rings, blur boxes, caption text and
  timing, stat lines, colors.
- Two compositions from the same config: `Launch-4x5` (1080x1350) and `Launch-16x9` (1920x1080), plus
  `Launch-1x1` if the 4:5 layout carries over cleanly.
- Dark background, white type, one accent color (taken from the Atha logo unless you prefer another),
  captions at 44 px or larger on 4:5, title-safe margins, no logo intro, no slow fades.
- In 4:5 the screen recording is shown as a zoomed crop that pans between the banner corner and the action,
  with captions in the band below it so they never cover the footage.

## 7. Open questions

1. **Call to action link.** The GitHub repo, a landing page, or a waitlist? Today the only install path is
   building from source with Xcode, Homebrew and Ollama, and the repo has no license, so I can't say "free",
   "open source" or "download".
2. **Your X handle** for the close card and post.
3. **Launch date** and time zone, for the posting checklist.
4. **Forge 2026:** how should it read on screen? ("3rd place, Forge 2026" or the full event name.)
5. **Early users:** keep "about 17", or is there an exact number? And are they all using it day to day?
6. **"Runs on device":** this is only true with the default local model. The app also offers the Anthropic
   API, which sends notification text to Anthropic. I've written "Runs on your Mac with a local model"
   and you need to record with Ollama. If you want "everything stays on your Mac", confirm you will never
   show or ship the API option as the default.
7. **Readable test messages:** the contrast shots only work if viewers can read the staged Slack text from the
   made-up test accounts. OK to leave that text unblurred? Anything else from a real person gets blurred.
8. **Slack:** I couldn't verify Slack banner parsing (no Slack fixture in the tests). Fine to do the test DM
   in checklist B6 first and fall back to Discord or Messages if needed?
9. **Hook choice:** A, B or C?
10. **The two labels:** "Real screen recording" chip and the automatic "2x" chip. Keep or drop?
11. **The empty-database swap** in checklist A1: OK, or would you rather record in a separate macOS user
    account (cleaner, but you would have to rebuild Atha, grant Accessibility and pull the model again there)?
12. **For the post thread:** what did you actually learn from the 45 interviews? I need 2 or 3 real findings
    in your words. I'll leave TODOs rather than guess.
13. **Accent color:** take it from the logo, or do you have a brand color?
