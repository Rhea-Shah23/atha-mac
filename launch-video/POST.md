# Atha launch post for X

Upload `out/atha-launch-16x9.mp4` with the main post (or the 9:16 cut, see the checklist). No link in the
main post: it goes in the first reply. Every claim here is something the app does today.

## Main post: pick one

**Version 1**

> My Mac decides who gets to interrupt me.
>
> I built Atha: it reads what I'm doing, holds pings that can wait, lets urgent ones through, and digests the rest. On device by default.
>
> The video is an animation of how it works.
>
> Reply with the message you would use to interrupt me.

**Version 2**

> Six pings from a friend. Zero broken focus. One exam change that got through anyway.
>
> That's Atha, a Mac menu bar app I built after surveying 125 students. The video is an animation of how it works.
>
> Reply with the message you would use to interrupt me.

**Version 3**

> Do Not Disturb treats "lol" and "exam moved to 2 PM" the same. I wanted something that can tell them apart.
>
> Atha holds the noise while I'm focused and hands me a digest later. The video is an animation of how it works.
>
> Reply with the message you would use to interrupt me.

## First reply: the link only

> https://github.com/Rhea-Shah23/atha-mac

## Thread (replies under the link)

**1/5: the problem**

> The problem: one ping is enough to break focus, and Do Not Disturb is a blunt switch. I surveyed 125 students and interviewed 45 to understand how notifications hit them while they study.

**2/5: how it works**

> How it works: Atha reads on-device signals (the app in front, the browser tab's domain, typing rhythm, meetings) and turns them into a focus score. Each notification gets an importance from 0 to 10. The deeper your focus, the higher the bar to show it now.

**3/5: what always gets through**

> What always gets through: 2FA codes, calls, calendar events starting soon, people you mark as VIPs, and your keywords. If anything fails or a decision takes longer than 2 seconds, the notification just shows.

**4/5: privacy**

> Privacy: by default it decides on your Mac with a local model. Browser tabs are cut down to a domain, private windows are ignored, and logs never contain notification text. It starts in Shadow mode, deciding without hiding anything, so you can check its calls first.

**5/5: where it is (optional, see NOTES.md)**

> Where it is now: about 17 early Mac users and 3rd place at Forge 2026. It's a macOS 14+ menu bar app you build from source for now. Repo is in the first reply.

TODO, if you want one more post: what the 45 interviews taught you, in your words. I won't write that for you.

## Alt text for the video

> Animation: a student codes while a friend sends six messages. Atha holds each one and counts it in the menu bar, lets a professor's exam change through, lets a message through during a video break, then shows a digest of the six held messages.

## First-hour plan

- [ ] The day before, message 5 to 10 real people in your network (classmates you interviewed, early Mac users,
      friends in your CS classes) with the time it goes live. Ask them to reply with an honest reaction or the
      message they would use to interrupt you, not just to like it.
- [ ] No engagement pods, reply rings or paid views.
- [ ] Post, then reply to yourself right away with the link, then post the thread under it.
- [ ] Pin the post.
- [ ] Stay on for the first hour and answer every comment quickly, with specifics (how it decides, what stays
      on the Mac, what Shadow mode is). Play along with the "interrupt me" replies: say whether Atha would hold
      it or let it through, and why.
- [ ] If someone asks whether the video is a screen recording, say plainly that it's an animation of how the
      app works, and point them to the repo.
- [ ] Which file: the 16:9 cut plays well everywhere. The 9:16 cut fills more of a phone screen; try it if most
      of your audience is on mobile.
