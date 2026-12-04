# Atha launch post for X

Every claim here is one the app supports today (see PLAN.md). No hashtags: none of them would help this
post more than the video does. Character counts follow X's rules (a link counts as 23).

## Main post: pick one

Upload the 4:5 file (`out/atha-launch-4x5.mp4`) natively with the post.

**Version 1** (straight)

> My Mac can tell when I'm focused.
>
> I built Atha, a menu bar app that holds the notifications that can wait while I'm deep in work, lets them through when I'm on a break, and keeps the rest in a digest.
>
> It runs on your Mac with a local model.

**Version 2** (how it decides)

> My Mac can tell when I'm focused, and it holds my notifications until I'm not.
>
> Atha sees what I'm doing (coding, a meeting, YouTube), rates each banner from 0 to 10, and decides: show it now, or save it for the digest.

**Version 3** (against Do Not Disturb)

> My Mac can tell when I'm focused.
>
> Do Not Disturb blocks almost everything, so you keep checking anyway. Atha holds only what can wait. Codes, calls and the people you pick always get through.
>
> Everything else waits in a digest.

## First reply: the link only

Post this right after the main post, as the first reply.

> https://github.com/Rhea-Shah23/atha-mac

## Thread (replies under the link)

**1/5: the problem**

> The problem: every ping pulls you out of your work, and Do Not Disturb has no idea what you're doing. Turn it on and you might miss the one message that mattered, so you check anyway.
>
> I surveyed 125 students and interviewed 45 to understand how this plays out.

**2/5: how it works**

> How it works: Atha reads on-device signals (the app in front, the browser tab's domain, typing rhythm, app switching, meetings, your calendar) and turns them into a focus score.
>
> Each banner gets an importance from 0 to 10. The deeper your focus, the higher the bar to show it.

**3/5: privacy**

> Privacy: by default it decides on your Mac with a local model through Ollama. Tabs are cut down to a domain the moment they're read, private windows are ignored, and logs never hold notification text. If anything fails, the notification just shows.

**4/5: what the interviews taught me**

> TODO: 2 or 3 real findings from the 45 interviews, in your words. A shape that works:
> "45 interviews taught me ___. The surprise was ___. That's why Atha ___."
> Do not post this one until it's filled in with what people actually said.

**5/5: try it**

> It's a macOS 14+ menu bar app. For now you build it from source (Xcode and Ollama). It starts in Shadow mode: it decides and logs but hides nothing, so you can check its calls before you trust it.
>
> https://github.com/Rhea-Shah23/atha-mac

## Alt text for the video

> Simulated demo of Atha on a Mac: a casual Slack message is held while coding, a similar one shows during a YouTube video, a message from a chosen contact gets through, then Atha's digest and focus panel.

## Posting checklist

- [ ] Fill in the interview post (4/5) or drop it and renumber the thread.
- [ ] Watch the final render on your phone with the sound off: every line readable, nothing private on screen.
- [ ] The banner shots are simulated and labeled "Simulated" on screen. Don't call the video a screen
      recording anywhere, and if someone asks, say it's a simulation of what the app does.
- [ ] Post from the desktop site or app, upload `out/atha-launch-4x5.mp4` natively (not a link), and add the alt text.
- [ ] Reply right away with the link (first reply), then post the thread under it.
- [ ] Pin the post to your profile.
- [ ] Stay around for the first hour and answer early replies quickly; they decide how far the post travels.
- [ ] Reply to questions with specifics (how it decides, what stays on the Mac) rather than "thanks!".
- [ ] When to post (TODO: launch date): for a US college audience, a weekday from Tuesday to Thursday,
      around 11:00 to 13:00 Eastern, catches East Coast lunch and West Coast mornings. That is a common rule
      of thumb, not something I measured. Avoid Friday evening and weekends. Note that early to mid
      December is finals season at many US colleges: the "stay focused" angle fits, but people have less
      time to scroll, and winter break starts soon after.
