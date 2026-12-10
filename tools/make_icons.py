"""Generates every icon of the Instrument face as a transparent PNG at 1:1 pixel size (icons rendered at 1.2-1.4 px per design unit)
for the Fenix 8 AMOLED 47/51 mm (454x454 screen).  Run:  python3 tools/make_icons.py"""
from PIL import Image, ImageDraw
import math, os

S = 8  # supersampling for clean anti-aliased edges
OUT = os.path.join(os.path.dirname(__file__), "..", "resources", "drawables")
CLEAR = (0, 0, 0, 0)

def rgb(h): return ((h >> 16) & 255, (h >> 8) & 255, h & 255, 255)
def dim(c, p): return (int(c[0] * p), int(c[1] * p), int(c[2] * p), 255)

C_BT, C_ALARM, C_DND = rgb(0x4DA3FF), rgb(0xFFC93C), rgb(0xB388FF)
C_HR, C_BB, C_GREEN, C_RED = rgb(0xFF4D6D), rgb(0x4DA3FF), rgb(0x7CFF6B), rgb(0xFF4D4D)
C_SUN, C_MOON, C_CLOUD, C_STORM = rgb(0xFFC93C), rgb(0xDDE6FF), rgb(0xE8EEF2), rgb(0xA0AAB4)
WHITE = (255, 255, 255, 255)

class Icon:
    def __init__(self, name, w, h, z=1.4):
        self.name, self.z = name, z
        self.W, self.H = math.ceil(w * z), math.ceil(h * z)
        self.k = S * z
        self.im = Image.new("RGBA", (self.W * S, self.H * S), CLEAR)
        self.d = ImageDraw.Draw(self.im)
    def circle(self, cx, cy, r, fill):
        k = self.k
        self.d.ellipse([(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k], fill=fill)
    def ellipse(self, cx, cy, rx, ry, fill):
        k = self.k
        self.d.ellipse([(cx - rx) * k, (cy - ry) * k, (cx + rx) * k, (cy + ry) * k], fill=fill)
    def ring(self, cx, cy, r, wd, col):
        self.circle(cx, cy, r + wd / 2, col)
        self.circle(cx, cy, r - wd / 2, CLEAR)
    def poly(self, pts, fill):
        self.d.polygon([(x * self.k, y * self.k) for x, y in pts], fill=fill)
    def line(self, pts, wd, col):
        k = self.k
        for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
            self.d.line([x1 * k, y1 * k, x2 * k, y2 * k], fill=col, width=max(1, int(wd * k)))
        for x, y in pts:
            self.circle(x, y, wd / 2, col)
    def rrect(self, x0, y0, x1, y1, radius, fill=None, outline=None, width=0):
        k = self.k
        self.d.rounded_rectangle([x0 * k, y0 * k, x1 * k, y1 * k], radius=radius * k,
                                 fill=fill, outline=outline, width=int(width * k))
    def save(self):
        self.im.resize((self.W, self.H), Image.LANCZOS).save(os.path.join(OUT, self.name + ".png"))

def arc_pts(cx, cy, r, a0, a1, n=24):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]

# ---- 24-unit icons scaled to 20 px ----
U = 0.8
def m(pts): return [(x * U + 0.4, y * U + 0.4) for x, y in pts]

def bluetooth(name, col):
    i = Icon(name, 20, 20)
    i.line(m([(7, 7), (17, 17), (12, 22), (12, 2), (17, 7), (7, 17)]), 1.8, col); i.save()

def alarm(name, col):
    i = Icon(name, 20, 20)
    i.ring(12 * U + .4, 13 * U + .4, 7 * U, 1.8, col)
    i.line(m([(12, 9), (12, 13), (14.5, 15)]), 1.8, col)
    i.line(m([(4, 6), (7, 3)]), 1.8, col)
    i.line(m([(20, 6), (17, 3)]), 1.8, col); i.save()

def moon(name, col):
    i = Icon(name, 20, 20)
    i.circle(12 * U + .4, 12 * U + .4, 8.5 * U, col)
    i.circle(16.5 * U + .4, 8.5 * U + .4, 7.2 * U, CLEAR); i.save()

bluetooth("bt_on", C_BT);   bluetooth("bt_off", dim(C_BT, .1))
alarm("alarm_on", C_ALARM); alarm("alarm_off", dim(C_ALARM, .1))
moon("dnd_on", C_DND);      moon("dnd_off", dim(C_DND, .1))

# ---- bell ----
i = Icon("bell", 20, 20)
i.line(arc_pts(10, 8, 5, 180, 360) + [(15, 12), (17, 15), (3, 15), (5, 12), (5, 8)], 1.8, WHITE)
i.circle(10, 17.5, 1.6, WHITE); i.save()

# ---- rain drop (16x20) and UV sun (20x20) ----
i = Icon("drop", 16, 20)
i.circle(8, 13, 6, C_BB); i.poly([(8, 2), (2.6, 11.2), (13.4, 11.2)], C_BB); i.save()

i = Icon("uv_sun", 20, 20)
i.ring(10, 10, 3.4, 1.8, C_SUN)
for k in range(8):
    a = k * math.pi / 4
    i.line([(10 + 6.3 * math.cos(a), 10 + 6.3 * math.sin(a)), (10 + 8.6 * math.cos(a), 10 + 8.6 * math.sin(a))], 1.8, C_SUN)
i.save()

# ---- weather (20x20) ----
def celestial(i, cx, cy, k, night, full):
    if night:
        i.circle(cx, cy, 6.2 * k, C_MOON)
        i.circle(cx + 3.6 * k, cy - 2.6 * k, 5.2 * k, CLEAR)
        if full:
            i.circle(3, 15, .9, WHITE); i.circle(16.5, 4, .8, WHITE)
    else:
        i.circle(cx, cy, 4.2 * k, C_SUN)
        if full:
            for n in range(8):
                a = n * math.pi / 4
                i.line([(cx + 6.3 * k * math.cos(a), cy + 6.3 * k * math.sin(a)),
                        (cx + 8.6 * k * math.cos(a), cy + 8.6 * k * math.sin(a))], 1.6, C_SUN)

def cloud(i, dx, dy, col):
    i.circle(8.5 + dx, 14.8 + dy, 2.7, col)
    i.circle(11.8 + dx, 11.8 + dy, 3.6, col)
    i.circle(15.2 + dx, 14.4 + dy, 3.0, col)
    i.poly([(8.5 + dx, 14.4 + dy), (15.2 + dx, 14.4 + dy), (15.2 + dx, 17.6 + dy), (8.5 + dx, 17.6 + dy)], col)

i = Icon("wx_clear_day", 20, 20);   celestial(i, 10, 10, 1, False, True); i.save()
i = Icon("wx_clear_night", 20, 20); celestial(i, 10, 10, 1, True, True);  i.save()
i = Icon("wx_partly_day", 20, 20);   celestial(i, 6.5, 6.5, .8, False, False); cloud(i, 0, 0, C_CLOUD); i.save()
i = Icon("wx_partly_night", 20, 20); celestial(i, 6.5, 6.5, .8, True, False);  cloud(i, 0, 0, C_CLOUD); i.save()
i = Icon("wx_cloudy", 20, 20); cloud(i, -1.5, -1, C_CLOUD); i.save()
i = Icon("wx_rain", 20, 20); cloud(i, -1.5, -3, C_CLOUD)
for x in (6.5, 10, 13.5): i.line([(x, 15.5), (x - 1.2, 18.7)], 1.5, C_BB)
i.save()
i = Icon("wx_snow", 20, 20); cloud(i, -1.5, -3, C_CLOUD)
for x, y in ((6.5, 16.8), (10, 18.4), (13.5, 16.8)): i.circle(x, y, 1.1, WHITE)
i.save()
i = Icon("wx_storm", 20, 20); cloud(i, -1.5, -3, C_STORM)
i.poly([(10.5, 13), (7.3, 17.5), (9.5, 17.5), (8.3, 20), (12.3, 15.6), (10.1, 15.6)], C_SUN); i.save()
i = Icon("wx_fog", 20, 20)
for (x1, x2, y) in ((3, 17, 6), (5, 15, 10), (3, 17, 14)): i.line([(x1, y), (x2, y)], 1.8, rgb(0x9AA5AE))
i.save()
i = Icon("wx_wind", 20, 20)
for (x2, y) in ((13, 7), (16, 11), (10, 15)): i.line([(2, y), (x2, y)], 1.8, rgb(0x9AC4E8))
i.save()

# ---- gauge icons ----
i = Icon("heart", 26, 22, z=1.2)
f = lambda x, y: (x * 1.3 - 2.5, y * 1.3 - 6)
for cx, cy in ((7.9, 10.6), (16.1, 10.6)):
    x, y = f(cx, cy); i.circle(x, y, 5.2 * 1.3, C_HR)
i.poly([f(2.9, 12.5), f(21.1, 12.5), f(12, 21)], C_HR); i.save()

i = Icon("bolt", 20, 30, z=1.2)
g = lambda x, y: ((x - 5) * 1.4 + 1, (y - 2) * 1.4 + 1)
i.poly([g(13, 2), g(5, 14), g(11, 14), g(10, 22), g(18, 10), g(12, 10)], C_BB); i.save()

# ---- steps feet (20x24) ----
i = Icon("feet", 20, 24)
i.ellipse(6, 14, 3.4, 5.5, C_GREEN); i.ellipse(6, 21.5, 2.8, 2.5, C_GREEN)
i.ellipse(15, 7, 3.4, 5.5, C_GREEN);  i.ellipse(15, 14.5, 2.8, 2.5, C_GREEN); i.save()

# ---- battery frame (46x20 units); the level fill is drawn live ----
for name, col in (("batt_frame", C_GREEN), ("batt_frame_low", C_RED)):
    i = Icon(name, 46, 20, z=1.3)
    i.rrect(1, 1, 40, 19, 5, outline=col, width=2)
    i.rrect(42, 6, 45.9, 14, 1.5, fill=col)
    i.save()
print("icons written to", os.path.abspath(OUT))
