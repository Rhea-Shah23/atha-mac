# Launch video: decisions and notes

"Try to interrupt me": a 38 s motion piece built entirely in Remotion, no footage. It replaces the earlier
footage and simulation versions (their PLAN.md is in git history, commit f88a864 and before).

## How each beat maps to what the app really does

| Beat | On screen | What Atha actually does (source) |
|---|---|---|
| 0 to 9 s | Six Chat messages from Jess land, get a "Held" tag and shrink into the menu bar counter, which rolls to 6 | In deep focus (score above .7) a banner needs importance 8+ to show (`Thresholds.swift`). A held banner is visible while the model decides, about a second, then Atha closes it (README, Known limitations). Menu bar text is "Focus .8 · N", and " · N" only appears once something is held (`AppModel.menuBarText`) |
| 9 to 13.8 s | The same six with no Atha: they pile up over the code, typing stops | The counterfactual. Real macOS shows newer banners and moves older ones to Notification Center; the pile is exaggerated on purpose and is labeled "Same pings. No Atha." |
| 14.5 to 18.4 s | Prof. Chen (Mail): "Exam moved to 2 PM today." stays, "Let through" tag, the cursor clicks it | A message rated 8+ shows in deep focus. If the professor were a VIP or "exam" a keyword, it would always show (`RuleEngine.swift`) |
| 18.5 to 25 s | App switcher to a video tab, "30 s later", menu bar reads "Free .4", Jess's "ok tacos at 7?" shows normally | Leisure needs only 3+ to show. The state has to hold for 20 s before it changes and the score is smoothed over 45 s, so 30 s after leaving a .8 focus the score is about .4 (`FocusScoring.swift`). The cut is labeled instead of hidden |
| 25.5 to 34 s | Clock flips to 5:00 PM, Atha's digest notification "Atha digest: 6 held / 1 may need a decision. Chat (Jess)", click, the Digest window | 17:00 is a default digest time. Notification title and body are the strings `AppModel.deliverDigest` builds. The window headline is the importance fallback's text ("6 held: 1 may need a decision, 0 informational, 5 to skip.") and reasons use the app's "(importance N < 8 in DEEP_FOCUS)" format |
| 34 to 38 s | End frame, then the blur clears back to frame 0 | Loops cleanly on X |

Counts are consistent everywhere: 6 held (counter, digest notification, Digest tab, group count), 1 let
through, 1 shown on the break, and "6 held. 1 needed you." matches "1 may need a decision" (the dinner one).

## Stylizations (drawn for readability, not app UI)

- The "Held" and "Let through" tags, and held banners shrinking into the counter. The real app just closes
  the banner; the tags are annotations in Atha's accent color.
- Atha's menu bar item as an accent pill. The real item is the tray icon plus plain text in the same format.
- Banners are spaced 1.2 s apart, not the brief's 0.8 s: macOS only shows the newest banner when one app sends
  faster than about one per second, so a faster burst is not what Atha would see.
- The app windows are generic and fictional: "Chat", "Mail", "Editor", "Browser", watch.example. No real
  brand names or logos.

## Other decisions

- Hook caption is "My Mac decides who interrupts me." (6 words): the brief's line was 7 words and the caption
  limit is 6.
- Captions are a burned-in layer on a dark plate in the bottom third. The camera keeps the action above them.
- One family: Geist, plus Geist Mono for code. Accent #8C8FFF (the logo's indigo) is used only for Atha. One
  corner radius (12 pt), layered soft shadows.
- Code highlighting avoids purple so the only purple-ish color on screen is Atha's.
- 9:16 is re-framed, not cropped: windows are tiled on the right half of the desktop in that format and the
  camera has its own keyframes.
- A small "An animation of how Atha works." line on the end card, and the posts say the same.
- No real screenshots: capturing the Atha popover and Digest would mean restarting your running copy of Atha,
  and real captures would show either your private data or the README demo data, which doesn't match the
  story's counts. The Digest window is rebuilt from `DigestView.swift` instead.

## Sound

All synthesized in `scripts/make-audio.ts` from the same timeline, nothing licensed: key clicks while typing,
a soft blip when banners land, a tick that steps up in pitch for each held banner, a low thud on the contrast
cut and brighter pops for the pile, a two-note bell for the exam message, band-passed noise whooshes on camera
moves, mouse clicks, a quiet low pad that drops out during the contrast, and a soft chord on the end card that
fades out before the loop point. Two-pass loudnorm. The final MP4s measure about -14.6 LUFS integrated with
true peak about -0.8 dBTP after AAC encoding. The video works fully muted.

## Self-review (scripts/review.sh)

- A frame every 0.5 s on a contact sheet for each format, captions at 390 px wide, first vs last frame.
- Fixed during review: the typing line hidden by the caption in the push-ins, the "Let through" tag outside the
  9:16 crop, an editor too wide for the 16:9 crop, a "· 0" counter the real app never shows, captions too
  small at phone width, a static end card, and a thumbnail rendered at the wrong size.
- Final numbers are in the report at the end of the run (`scripts/render.sh`, `scripts/review.sh`).

## Could not verify

- That the local model (llama3.2:3b) would actually rate these exact messages as shown (Jess at 2 and 6,
  "Exam moved to 2 PM today." at 8+, "ok tacos at 7?" at 3+). The README calls it fast but noisy.
- Exact score values in real use. ".8" and ".4" follow the formula, but your typing and app history change them.
- Pixel accuracy against current macOS banners and the app switcher: they are generic recreations.
- Forge 2026 and the ~17 early users: you listed them as allowed facts this time, but asked earlier to leave
  them out. They are only in an optional fifth thread post in POST.md, not in the video.
