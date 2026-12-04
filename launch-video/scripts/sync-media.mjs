// Mirrors footage/, assets/audio/ and the logo into public/ (Remotion's static folder) and writes
// src/generated/media.json with each file's size and duration, so scenes know which footage exists
// and render a labeled placeholder for anything missing. Run automatically by npm run dev / render.
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const pub = path.join(root, "public");
const VIDEO = new Set([".mov", ".mp4", ".m4v", ".webm"]);
const AUDIO = new Set([".mp3", ".m4a", ".aac", ".wav"]);

function mirror(srcDir, destDir, exts) {
  fs.mkdirSync(destDir, { recursive: true });
  const wanted = fs.existsSync(srcDir)
    ? fs.readdirSync(srcDir).filter((f) => exts.has(path.extname(f).toLowerCase()) && !f.startsWith("."))
    : [];
  for (const f of fs.readdirSync(destDir)) {
    if (!wanted.includes(f)) fs.rmSync(path.join(destDir, f), { force: true });
  }
  for (const f of wanted) {
    const src = path.join(srcDir, f);
    const dest = path.join(destDir, f);
    const s = fs.statSync(src);
    if (fs.existsSync(dest)) {
      const d = fs.statSync(dest);
      if (d.ino === s.ino || (d.size === s.size && d.mtimeMs >= s.mtimeMs)) continue;
      fs.rmSync(dest);
    }
    try {
      fs.linkSync(src, dest); // a hard link: no extra disk space for large recordings
    } catch {
      fs.copyFileSync(src, dest);
    }
  }
  return wanted;
}

function probe(file) {
  const bin = path.join(root, "node_modules", ".bin", "remotion");
  const out = execFileSync(
    bin,
    ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,width,height,r_frame_rate:format=duration", "-of", "json", file],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  const j = JSON.parse(out.slice(out.indexOf("{")));
  const v = (j.streams || []).find((s) => s.codec_type === "video");
  const [n, d] = (v?.r_frame_rate || "0/1").split("/").map(Number);
  return {
    width: v?.width ?? null,
    height: v?.height ?? null,
    fps: d ? Math.round((n / d) * 100) / 100 : null,
    duration: Number(j.format?.duration ?? 0),
  };
}

const manifest = { footage: {}, audio: {}, stills: {} };
for (const f of mirror(path.join(root, "footage"), path.join(pub, "footage"), VIDEO)) {
  try {
    manifest.footage[f] = probe(path.join(pub, "footage", f));
  } catch (e) {
    console.warn(`sync-media: could not read footage/${f}, it will render as a placeholder (${e.message.split("\n")[0]})`);
  }
}
for (const f of mirror(path.join(root, "assets", "audio"), path.join(pub, "audio"), AUDIO)) {
  try {
    manifest.audio[f] = { duration: probe(path.join(pub, "audio", f)).duration };
  } catch (e) {
    console.warn(`sync-media: could not read assets/audio/${f} (${e.message.split("\n")[0]})`);
  }
}
// Windows Atha rendered itself from made-up demo data (scripts/readme-screenshots.sh), used as stills.
manifest.stills = {};
fs.mkdirSync(path.join(pub, "stills"), { recursive: true });
for (const f of ["digest.png", "menu-panel.png"]) {
  const src = path.join(root, "..", "docs", "assets", f);
  if (!fs.existsSync(src)) continue;
  fs.copyFileSync(src, path.join(pub, "stills", f));
  const { width, height } = probe(src);
  manifest.stills[f] = { width, height };
}
fs.mkdirSync(path.join(pub, "brand"), { recursive: true });
fs.copyFileSync(path.join(root, "assets", "logo.png"), path.join(pub, "brand", "logo.png"));

fs.mkdirSync(path.join(root, "src", "generated"), { recursive: true });
fs.writeFileSync(path.join(root, "src", "generated", "media.json"), JSON.stringify(manifest, null, 2) + "\n");

const found = Object.keys(manifest.footage);
console.log(`sync-media: ${found.length} footage file(s)${found.length ? ": " + found.join(", ") : ""}; ${Object.keys(manifest.audio).length} audio file(s)`);
