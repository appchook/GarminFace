"""Builds the bitmap fonts (BMFont text format .fnt + .png atlas) for the big time and the seconds.
Only the glyphs 0-9 and ':' are included.  Usage:
    python3 tools/make_font.py [path/to/font.ttf]
Digit heights are in px on the 454x454 screen of the Fenix 8 AMOLED 47/51 mm."""
import sys, os, math
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
TTF = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "fonts", "RussoOne-Regular.ttf")
OUT = os.path.join(HERE, "..", "resources", "fonts")
CHARS = "0123456789:"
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
        f'common lineHeight={asc} base={asc} scaleW={W} scaleH={H} pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4',
        f'page id=0 file="{name}.png"',
        f'chars count={len(g)}',
    ]
    for x in g:
        lines.append(f'char id={ord(x["ch"])} x={x["x"]} y={x["y"]} width={x["w"]} height={x["h"]} '
                     f'xoffset={x["xo"]} yoffset={asc + x["t"]} xadvance={x["advx"] + spacing} page=0 chnl=15')
    open(os.path.join(OUT, name + ".fnt"), "w").write("\n".join(lines) + "\n")
    if name == "time_font":
        # outlined twin for the always-on display: identical metrics/positions, only the atlas differs
        T, K = 1.5, 4                                 # outline thickness (px, drawn inside the glyph), supersampling
        fk = ImageFont.truetype(TTF, f.size * K)
        atlas2 = Image.new("L", (W, H), 0)
        for x in g:
            P = int(K * T) + 2                                  # margin so erosion also works at the glyph's own edges
            cell = Image.new("L", (x["w"] * K + 2 * P, x["h"] * K + 2 * P), 0)
            ImageDraw.Draw(cell).text((P - x["l"] * K, P - x["t"] * K), x["ch"], font=fk, fill=255, anchor="ls")
            ring = ImageChops.subtract(cell, cell.filter(ImageFilter.MinFilter(int(2 * K * T) + 1)))
            ring = ring.crop((P, P, P + x["w"] * K, P + x["h"] * K))
            atlas2.paste(ring.resize((x["w"], x["h"]), Image.LANCZOS), (x["x"], x["y"]))
        rgba2 = Image.new("RGBA", (W, H), (255, 255, 255, 0))
        rgba2.putalpha(atlas2)
        rgba2.save(os.path.join(OUT, name + "_outline.png"))
        open(os.path.join(OUT, name + "_outline.fnt"), "w").write(
            "\n".join(l.replace(f'file="{name}.png"', f'file="{name}_outline.png"') for l in lines) + "\n")
    print(f"{name}: digits {cap}px, atlas {W}x{H}, lineHeight {asc}")
