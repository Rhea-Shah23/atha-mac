# Step 0 feasibility spike: findings

Tested 2026-12-03 on **macOS 26.6.2 (25G83)**, Apple M4. Result: **pass**. Banner text can be read and
banners can be dismissed through Accessibility, so the fallback (usernoted DB polling plus a Focus
shortcut) was not needed.

Run it: `Spike/build.sh && open -n Spike/build/AthaSpike.app --args --dismiss` (add `--open-nc-after 5`
to toggle the Notification Center panel). It logs to `~/Library/Logs/Atha/spike.log`. It needs its own
Accessibility grant, and while running with `--dismiss` it closes **every** banner, so quit it when done
(`pkill -f AthaSpike`).

## Live banner AX structure

```
AXWindow sub=AXSystemDialog title="Notification Center"
  AXGroup sub=AXHostingView
    AXGroup
      AXScrollArea
        AXGroup sub=AXNotificationCenterBanner id=<UUID> desc="Script Editor, Slack, Priya, Quarterly numbers are due today"
                actions=[AXPress, Name:Show Details, Name:Show, Name:Close]
          AXStaticText id=title    value="Slack"
          AXStaticText id=subtitle value="Priya"
          AXStaticText id=body     value="Quarterly numbers are due today"
      AXGroup id=widgets-overlay-view
```

- `AXDescription` = `"<source app>, <title>, <subtitle>, <body>"`, sometimes followed by `", stacked"` or `", from iPhone"`.
- Subrole variants: `AXNotificationCenterBanner`, `...BannerStack`, `...Alert`, `...AlertStack`.
- Time-sensitive notifications add `AXStaticText id=header value="TIME SENSITIVE"`.
- Desktop widgets live in the same process (e.g. a window titled "Month and upcoming events"); they are not notifications.

## Dismissal

`AXUIElementPerformAction(banner, "Name:Close\nTarget:0x0\nSelector:(null)")` returned success 11 of 11
times. The NC window is destroyed about 250 ms later. Detection to dismissal took 50 to 90 ms.

## Detection

- `AXCreated`, `AXWindowCreated` and `AXLayoutChanged` on the app element fire when a banner appears.
- **But** when the NC window is already up (one banner replacing another), one banner was seen only by
  the 250 ms poll. Atha uses both.

## Caveats

1. **Coalescing.** When banners from the same app arrive faster than about 1 per second, Notification Center
   only shows the newest; the rest go straight to history without ever being a banner (2 of 5 in a
   0.3 s burst). They never interrupt the user, but Atha does not see or log them.
2. **osascript attribution.** `display notification` banners belong to "Script Editor". Atha treats the
   title as the app for simulated banners.
3. **Open panel looks like banners.** With the Notification Center panel open, history items use the same
   `AXNotificationCenterBanner` subrole. The panel is identifiable by `AXGroup id=AXNotificationListItems`,
   `AXButton id=AXShowHistoryButton` ("75 more notifications") and the widgets grid. Atha skips processing
   whenever those are present, so it never closes history you are looking at.
4. Notification Center's AX tree is private and undocumented; a macOS update can change it. Unknown
   formats are logged and left visible (SHOW).
