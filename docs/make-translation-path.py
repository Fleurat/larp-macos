#!/usr/bin/env python3
"""Writes docs/translation-path-light.svg and docs/translation-path-dark.svg for README.md's Translation path.
Edit `stages` and run again: python3 docs/make-translation-path.py"""
import os

OUT = os.path.dirname(os.path.abspath(__file__))

# (label, what it is, lines under it, badge or "")
stages = [
    ("Xbox Series title", "x86-64 code, Xbox system APIs, console GPU commands and shaders", [], "your files"),
    ("larp-mac.exe", "larp with its macOS patches, built as a Windows x86-64 program", [
        "loads the game and patches it in memory",
        "runs the Xbox system APIs itself (memory, storage, input, saves, audio)",
        "turns the console's GPU work into Direct3D 12 and its shaders into DXIL",
    ], "this repository"),
    ("CrossOver Preview", "Wine: runs Windows programs on macOS, in the bottle “CNF Larp”", [
        "D3DMetal: Direct3D 12 → Metal, DXIL → Metal shaders, DLSS → MetalFX",
    ], ""),
    ("Rosetta 2", "runs all the x86-64 code (game, larp, Wine) on Apple Silicon", [], ""),
    ("macOS", "Metal · Apple GPU", [], ""),
]

# GitHub's own light and dark colours, as in make-requirements.py
themes = {
    "light": dict(bg="#ffffff", border="#d1d9e0", label="#59636e", main="#1f2328", sub="#59636e",
                  card="#f6f8fa", pill_bg="#ddf4ff", pill_fg="#0969da"),
    "dark": dict(bg="#0d1117", border="#3d444d", label="#9198a1", main="#f0f6fc", sub="#9198a1",
                 card="#151b23", pill_bg="#121d2f", pill_fg="#4493f8"),
}

W, PAD, GAP = 880, 24, 28           # width, outer padding, space between cards (holds the arrow)
TOP, LINE = 48, 21                  # card height without lines, height of each line under it
LX, MX = PAD + 20, 214              # label x, text x
FONT = "-apple-system, BlinkMacSystemFont, 'Segoe UI', 'Noto Sans', Helvetica, Arial, sans-serif"


def esc(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


heights = [TOP + LINE * len(s[2]) + (8 if s[2] else 0) for s in stages]
H = PAD * 2 + sum(heights) + GAP * (len(stages) - 1)

for name, c in themes.items():
    p = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
         f'font-family="{FONT}" role="img">',
         f'<rect x="0.5" y="0.5" width="{W-1}" height="{H-1}" rx="8" fill="{c["bg"]}" stroke="{c["border"]}"/>']
    y = PAD
    for i, ((label, main, lines, badge), h) in enumerate(zip(stages, heights)):
        mine = badge == "this repository"
        stroke = c["pill_fg"] if mine else c["border"]
        p.append(f'<rect x="{PAD+0.5}" y="{y+0.5}" width="{W-2*PAD-1}" height="{h-1}" rx="6" '
                 f'fill="{c["card"]}" stroke="{stroke}"/>')
        t = y + 29
        p.append(f'<text x="{LX}" y="{t}" font-size="13" font-weight="600" fill="{c["label"]}" '
                 f'letter-spacing="0.4">{esc(label)}</text>')
        p.append(f'<text x="{MX}" y="{t}" font-size="15" font-weight="600" fill="{c["main"]}">{esc(main)}</text>')
        for j, ln in enumerate(lines):
            ly = t + 26 + j * LINE
            p.append(f'<circle cx="{MX+3}" cy="{ly-4.5}" r="2" fill="{c["sub"]}"/>')
            p.append(f'<text x="{MX+14}" y="{ly}" font-size="13.5" fill="{c["sub"]}">{esc(ln)}</text>')
        if badge:  # on the card's top edge, at the right: clear of the text in any font
            pw = 8 + len(badge) * 7.2
            px = W - PAD - 16 - pw
            by = y + 0.5 - 10  # centred on the edge
            bg, fg = (c["pill_bg"], c["pill_fg"]) if mine else (c["bg"], c["label"])
            edge = "" if mine else f' stroke="{c["border"]}"'
            p.append(f'<rect x="{px}" y="{by}" width="{pw}" height="20" rx="10" fill="{bg}"{edge}/>'
                     f'<text x="{px+pw/2}" y="{by+14}" font-size="11.5" font-weight="600" fill="{fg}" '
                     f'text-anchor="middle">{esc(badge)}</text>')
        y += h
        if i < len(stages) - 1:  # arrow down to the next card, under the label
            ax = LX + 40
            p.append(f'<line x1="{ax}" x2="{ax}" y1="{y+4}" y2="{y+GAP-8}" stroke="{c["label"]}" stroke-width="1.5"/>'
                     f'<path d="M{ax-4.5} {y+GAP-10} L{ax} {y+GAP-4} L{ax+4.5} {y+GAP-10}" fill="none" '
                     f'stroke="{c["label"]}" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>')
            y += GAP
    p.append("</svg>")
    with open(os.path.join(OUT, f"translation-path-{name}.svg"), "w", encoding="utf-8") as f:
        f.write("\n".join(p) + "\n")
print("wrote translation-path-light.svg and translation-path-dark.svg")
