import React from "react";
import { clamp, expoOut, springAt } from "../ease";
import { CODE_BEFORE, CODE_TYPED, T, TYPING, type FormatId } from "../story";
import { C, LAYOUT, R, mono, sans, shadow, tight } from "../theme";
import { Lights } from "./Desktop";

/** The code as typed at a character count: lines so far, and where the caret is. */
function typedState(chars: number) {
  const lines: string[] = [];
  let left = chars;
  let lineStart = 0; // characters typed before the current line
  for (const full of CODE_TYPED) {
    const indent = full.length - full.trimStart().length;
    const body = full.trimStart();
    if (left <= 0) break;
    lines.push(" ".repeat(indent) + body.slice(0, left));
    if (left < body.length) { left = 0; break; }
    lineStart += body.length;
    left -= body.length;
  }
  return { lines, lineStart };
}

/** A dark code editor. `frozenAt` stops the typing (the contrast cut, where the student gets buried). */
export const Editor: React.FC<{ t: number; format: FormatId; frozenAt?: number }> = ({ t, format, frozenAt }) => {
  const L = LAYOUT[format];
  const r = L.editor;
  const tt = frozenAt !== undefined ? Math.min(t, frozenAt) : t;
  const chars = Math.max(0, Math.floor((Math.min(tt, TYPING.until) - TYPING.from) * TYPING.cps));
  const { lines: typed, lineStart } = typedState(chars);
  const all = [...CODE_BEFORE, ...typed];
  const active = all.length - 1;

  // Keep the active line on a fixed row; scroll smoothly when a new line starts.
  const titleH = 38;
  const codeH = r.h - titleH - L.termH;
  const rows = Math.floor((codeH - 20) / L.lineH);
  // The typing line stays above the caption band, even in the tight push-ins: row 5 wide, row 14 tall.
  const anchor = Math.min(rows - 4, format === "16x9" ? 5 : 14);
  // When a new line starts, ease from the previous scroll position to the new one.
  const startT = TYPING.from + lineStart / TYPING.cps;
  const p = expoOut(clamp((tt - startT) / 0.22));
  const scrollFor = (a: number) => Math.max(0, a - anchor) * L.lineH;
  const scroll = scrollFor(active - 1) + (scrollFor(active) - scrollFor(active - 1)) * p;

  const typing = tt < TYPING.until && (frozenAt === undefined || t < frozenAt);
  const caretOn = typing || Math.floor(t * 1.8) % 2 === 0;

  return (
    <div
      style={{
        position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, borderRadius: R, overflow: "hidden",
        backgroundColor: C.window, boxShadow: `${shadow}, inset 0 0 0 1px ${C.line}`, display: "flex", flexDirection: "column",
      }}
    >
      <div style={{ height: titleH, flexShrink: 0, backgroundColor: C.chrome, display: "flex", alignItems: "center", padding: "0 14px", position: "relative", borderBottom: `1px solid ${C.line}` }}>
        <Lights />
        <span style={{ position: "absolute", left: 0, right: 0, textAlign: "center", fontFamily: sans, fontSize: 13.5, fontWeight: 500, color: C.muted, letterSpacing: tight }}>
          graph.py · algo-hw
        </span>
      </div>
      <div style={{ height: codeH, position: "relative", overflow: "hidden", fontFamily: mono, fontSize: L.codeSize, lineHeight: `${L.lineH}px` }}>
        <div style={{ position: "absolute", left: 0, right: 0, top: 14 - scroll }}>
          {all.map((line, i) => (
            <div key={i} style={{ display: "flex", whiteSpace: "pre", backgroundColor: i === active ? "rgba(255,255,255,0.035)" : undefined }}>
              <span style={{ width: format === "16x9" ? 58 : 44, textAlign: "right", paddingRight: format === "16x9" ? 20 : 14, color: i === active ? C.muted : C.faint, flexShrink: 0 }}>
                {i + 1}
              </span>
              <span>
                <Python line={line} />
                {i === active && caretOn ? <span style={{ display: "inline-block", width: 2, height: L.lineH - 6, verticalAlign: "middle", backgroundColor: C.text }} /> : null}
              </span>
            </div>
          ))}
        </div>
      </div>
      <Terminal t={t} format={format} frozen={frozenAt !== undefined} />
    </div>
  );
};

const Terminal: React.FC<{ t: number; format: FormatId; frozen: boolean }> = ({ t, format, frozen }) => {
  const L = LAYOUT[format];
  const passed = t >= T.testsPass;
  const flash = passed ? Math.max(0, 1 - (t - T.testsPass) / 0.6) : 0;
  const pop = springAt(t, T.testsPass);
  const fs = format === "16x9" ? 14.5 : 12.5;
  return (
    <div style={{ height: L.termH, flexShrink: 0, borderTop: `1px solid ${C.line}`, backgroundColor: "#111115", padding: "12px 18px", boxSizing: "border-box", fontFamily: mono, fontSize: fs, lineHeight: 1.75 }}>
      <div style={{ fontFamily: sans, fontSize: 11.5, fontWeight: 600, letterSpacing: "0.08em", color: C.faint }}>TERMINAL</div>
      <div style={{ color: C.muted }}>$ ptw tests/</div>
      {passed || frozen ? null : <div style={{ color: C.faint }}>watching for changes…</div>}
      {passed && !frozen ? (
        <div style={{ display: "flex", alignItems: "center", gap: 10, color: C.ok, backgroundColor: `rgba(108,203,138,${0.18 * flash})`, borderRadius: R / 2, padding: "0 6px", marginLeft: -6, transform: `translateY(${(1 - pop) * 6}px)` }}>
          <svg width="15" height="15" viewBox="0 0 16 16"><rect width="16" height="16" rx="4" fill={C.ok} /><path d="M4.5 8.3l2.3 2.3 4.7-5" stroke="#0B140E" strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round" /></svg>
          12 passed in 0.31s
        </div>
      ) : null}
    </div>
  );
};

const KW = new Set(["import", "from", "class", "def", "while", "if", "for", "in", "return", "break", "continue", "and", "or", "not", "is", "None"]);
const BUILTIN = new Set(["float", "dict", "list", "defaultdict", "heapq", "self"]);

/** Python highlighting: orange keywords, cyan function names, green strings, yellow numbers. No purple: that's Atha's. */
const Python: React.FC<{ line: string }> = ({ line }) => {
  const parts = line.split(/("[^"]*"|\b\w+\b)/g);
  let afterDef = false;
  return (
    <>
      {parts.map((tok, i) => {
        let color: string | undefined = "#D6D8DE";
        if (tok.startsWith("\"")) color = "#A8D5A2";
        else if (/^\d+$/.test(tok)) color = "#F0C674";
        else if (KW.has(tok)) color = "#E8A36B";
        else if (afterDef && /^\w+$/.test(tok)) color = "#7CC6E6";
        else if (tok === "self") color = "#E39090";
        else if (BUILTIN.has(tok)) color = "#7CC6E6";
        else if (/^[A-Z_]+$/.test(tok) && tok.length > 1) color = "#F0C674";
        else if (/^[A-Z]\w+$/.test(tok)) color = "#7CC6E6";
        if (/^\w+$/.test(tok)) afterDef = tok === "def" || tok === "class";
        return <span key={i} style={{ color }}>{tok}</span>;
      })}
    </>
  );
};
