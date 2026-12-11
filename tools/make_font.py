"""Builds the bitmap fonts (BMFont text format .fnt + .png atlas) for the big time and the seconds.
Only the glyphs 0-9 and ':' are included.  Usage:
    python3 tools/make_font.py [path/to/font.ttf]
Digit heights are in px on the 454x454 screen of the Fenix 8 AMOLED 47/51 mm."""
import sys, os, math
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
TTF = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "fonts", "RussoOne-Regular.ttf")
OUT = os.path.join(HERE, "..", "resources", "fonts")
CHARS = "0123456789:"
HATCH_PITCH = 15      # distance between the lines (px, measured horizontally).  BIGGER = lines farther apart.
                      # For the lines to continue seamlessly from one digit into the next it must divide the
                      # digit advance evenly; the script prints the valid values (for Russo One: 3, 5, 15, 25, 75).
HATCH_DUTY = 0.25     # share of the interior covered by lines: 0.25 = a quarter filled.  This only changes the
                      # line THICKNESS (thickness = pitch * duty); it does not change the spacing.
COLON_OFFSET = 0      # fine-tune the colon's vertical position (px, + = down).  0 = centred on the digits.
HATCH_GAP = 1         # px of empty space between the outline and the lines
SPECS = [("time_font", 86, 2), ("sec_font", 26, 1)]   # name, digit height px, extra letter spacing px
os.makedirs(OUT, exist_ok=True)

def fit(cap):
    s = float(cap)
    for _ in range(40):
        f = ImageFont.truetype(TTF, s)
        top = f.getbbox("1", anchor="ls")[1]
        if abs(-top - cap) <= 0.3:
            break
        s *= cap / -top
    return f

for name, cap, spacing in SPECS:
    f = fit(cap)
    g = []
    for ch in CHARS:
        l, t, r, b = f.getbbox(ch, anchor="ls")
        l, t, r, b = math.floor(l), math.floor(t), math.ceil(r), math.ceil(b)
        g.append(dict(ch=ch, l=l, t=t, w=r - l, h=b - t, adv=f.getlength(ch)))
    # tabular digits: every digit gets the same advance (the widest one) and its ink is centred in that cell,
    # so the time/seconds never change width as the digits tick
    A = max(int(round(x["adv"])) for x in g if x["ch"].isdigit())
    for x in g:
        if x["ch"].isdigit():
            x["xo"] = int(round((A - x["w"]) / 2))
            x["advx"] = A
        else:
            x["xo"] = x["l"]
            x["advx"] = int(round(x["adv"]))
    asc = max(-x["t"] for x in g)          # line box = from top of tallest digit down to the baseline,
    # Round digits overshoot the baseline by a pixel or two.  The watch clips every glyph to the font's line box,
    # so the box needs a margin below (and, to keep VCENTER on the digit centre, the same above) the digits;
    # without it the bottom of round digits is cut off -- very visible on the thin outline.
    pad = max(1, max(x["t"] + x["h"] for x in g)) + 1
    base = asc + pad
    line_h = asc + 2 * pad
    # vertical placement of every glyph inside the line box; the colon is re-centred on the digit height
    # (the font draws it low, sitting near the baseline)
    for x in g:
        x["yo"] = base + x["t"]
        if x["ch"] == ":":
            x["yo"] += int(round(-cap / 2 - (x["t"] + x["h"] / 2))) + COLON_OFFSET          # line box = from top of tallest digit down to the baseline,
    pad = 2
    W = sum(x["w"] + pad for x in g) + pad
    H = max(x["h"] for x in g) + 2 * pad
    atlas = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(atlas)
    cx = pad
    for x in g:
        d.text((cx - x["l"], pad - x["t"]), x["ch"], font=f, fill=255, anchor="ls")
        x["x"], x["y"] = cx, pad
        cx += x["w"] + pad
    rgba = Image.new("RGBA", (W, H), (255, 255, 255, 0))      # white glyphs, coverage in alpha
    rgba.putalpha(atlas)
    rgba.save(os.path.join(OUT, name + ".png"))
    lines = [
        f'info face="{os.path.basename(TTF)}" size={int(round(f.size))} bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=1 aa=1 padding=0,0,0,0 spacing=0,0 outline=0',
        f'common lineHeight={line_h} base={base} scaleW={W} scaleH={H} pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4',
        f'page id=0 file="{name}.png"',
        f'chars count={len(g)}',
    ]
    for x in g:
        lines.append(f'char id={ord(x["ch"])} x={x["x"]} y={x["y"]} width={x["w"]} height={x["h"]} '
                     f'xoffset={x["xo"]} yoffset={x["yo"]} xadvance={x["advx"] + spacing} page=0 chnl=15')
    open(os.path.join(OUT, name + ".fnt"), "w").write("\n".join(lines) + "\n")
    if name == "time_font":
        # twins for the always-on display: identical metrics/positions, only the atlas differs
        #   _outline : outline only
        #   _hatch   : outline + diagonal line pattern inside the digits ("half full")
        T, K = 2, 4                                 # outline thickness (px, drawn inside the glyph), supersampling
        adv = A + spacing
        pitch = HATCH_PITCH
        valid = [d for d in range(3, adv + 1) if adv % d == 0]
        if adv % pitch != 0:
            print(f"WARNING: HATCH_PITCH={pitch} does not divide the digit advance ({adv}px): the lines will show a "
                  f"small step between neighbouring digits.  Seamless pitches: {valid}")
        fk = ImageFont.truetype(TTF, f.size * K)
        P = int(K * T) + 2                            # margin so erosion also works at the glyph's own edges
        atlas_o = Image.new("L", (W, H), 0)
        atlas_h = Image.new("L", (W, H), 0)
        for x in g:
            cw, ch_ = x["w"] * K + 2 * P, x["h"] * K + 2 * P
            cell = Image.new("L", (cw, ch_), 0)
            ImageDraw.Draw(cell).text((P - x["l"] * K, P - x["t"] * K), x["ch"], font=fk, fill=255, anchor="ls")
            inner = cell.filter(ImageFilter.MinFilter(int(2 * K * T) + 1))
            ring = ImageChops.subtract(cell, inner)
            # diagonal stripes in "pen-origin" coordinates (u = x from the pen position, v = y from the line top),
            # so neighbouring digits (spaced by a multiple of the pitch) continue each other's lines
            X, Y = np.meshgrid(np.arange(cw), np.arange(ch_))
            u = x["xo"] + (X - P + 0.5) / K
            v = x["yo"] + (Y - P + 0.5) / K
            stripes = (((u + v) % pitch) < pitch * HATCH_DUTY).astype(np.uint8) * 255
            fill = ImageChops.multiply(inner.filter(ImageFilter.MinFilter(int(2 * K * HATCH_GAP) + 1)),
                                       Image.fromarray(stripes, "L"))
            hatch = ImageChops.lighter(ring, fill)
            crop = (P, P, P + x["w"] * K, P + x["h"] * K)
            atlas_o.paste(ring.crop(crop).resize((x["w"], x["h"]), Image.LANCZOS), (x["x"], x["y"]))
            atlas_h.paste(hatch.crop(crop).resize((x["w"], x["h"]), Image.LANCZOS), (x["x"], x["y"]))
        for suffix, atlas_v in (("_outline", atlas_o), ("_hatch", atlas_h)):
            rgba_v = Image.new("RGBA", (W, H), (255, 255, 255, 0))
            rgba_v.putalpha(atlas_v)
            rgba_v.save(os.path.join(OUT, name + suffix + ".png"))
            open(os.path.join(OUT, name + suffix + ".fnt"), "w").write(
                "\n".join(l.replace(f'file="{name}.png"', f'file="{name}{suffix}.png"') for l in lines) + "\n")
        print(f"hatch: pitch {pitch}px, duty {HATCH_DUTY} -> line thickness {pitch * HATCH_DUTY:.2f}px "
              f"(digit advance {adv}px; seamless pitches: {valid})")
    print(f"{name}: digits {cap}px, atlas {W}x{H}, lineHeight {line_h} (margin {pad}px), "
          f"glyphs fit: {all(x['yo'] >= 0 and x['yo'] + x['h'] <= line_h for x in g)}")
