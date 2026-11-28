#!/usr/bin/env python3
"""WriteWise app icon (original design): green gradient (#15C47E), white keyboard, white check badge."""
import os
from PIL import Image, ImageDraw, ImageFilter

S = 2048
OUT = os.path.join(os.path.dirname(__file__), "..", "WriteWise", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png")

top, bot = (38, 214, 142), (6, 104, 66)
grad = Image.linear_gradient("L").resize((S, S))
img = Image.composite(Image.new("RGB", (S, S), bot), Image.new("RGB", (S, S), top), grad).convert("RGBA")

glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(glow).ellipse([S * .1, S * .05, S * .9, S * .7], fill=(170, 255, 215, 90))
img = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(180)))

d = ImageDraw.Draw(img)
kb = [S * .14, S * .46, S * .86, S * .84]
d.rounded_rectangle(kb, int(S * .06), fill=(255, 255, 255, 255))
kw, kh, gap = S * .058, S * .07, S * .016
y = kb[1] + S * .045
for row, n in enumerate([9, 8, 7]):
    total = n * kw + (n - 1) * gap
    x = (S - total) / 2
    for i in range(n):
        d.rounded_rectangle([x, y, x + kw, y + kh], int(S * .012), fill=(21, 196, 126, 255) if (row, i) == (1, 3) else (212, 236, 225, 255))
        x += kw + gap
    y += kh + gap
d.rounded_rectangle([S * .32, y, S * .68, y + kh * .8], int(S * .02), fill=(212, 236, 225, 255))

cx, cy, r = S * .5, S * .27, S * .15
d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255, 255))
w = int(S * .035)
d.line([(cx - r * .45, cy + r * .02), (cx - r * .1, cy + r * .38), (cx + r * .5, cy - r * .35)], fill=(21, 196, 126, 255), width=w, joint="curve")

img = img.convert("RGB").resize((1024, 1024), Image.LANCZOS)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
img.save(OUT, "PNG")
print("wrote", OUT)
