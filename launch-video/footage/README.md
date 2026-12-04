# Footage

Optional. The current cut needs no recordings: banner shots are simulated and the Digest and panel shots
are Atha's own windows. To use a real take instead, put it here and change that clip to `kind: "footage"`
in `src/video.config.ts` (fields: `file`, `needs`, `in`, optional `out` and `speed`).

Put the screen recordings here with exactly these names (see `../PLAN.md` for what each take needs).
Anything missing renders as a labeled placeholder, so the video always previews.

| File | Shots | What it shows |
|---|---|---|
| `01_hold_vscode.mov` | S1, S2, S3 | Typing in VS Code at Focus .7+, a casual Slack DM arrives and is held |
| `02_flow_youtube.mov` | S4 | Switch to YouTube in Chrome, wait for Free, a similar DM arrives and stays |
| `03_vip_shows.mov` | S5 | Back in VS Code at Focus .7+, a DM from the VIP test sender arrives and stays |
| `04_digest.mov` | S6 | Open the Digest from the menu bar panel, scroll slowly |
| `05_why_panel.mov` | S7 | Click the tray icon, click Why?, hold still |

Recordings are git-ignored: the repo is public and a take can show something private. After adding a file,
open `npm run dev`, scrub it, and set its trims, camera keys, highlights and blur boxes in
`src/video.config.ts`.
