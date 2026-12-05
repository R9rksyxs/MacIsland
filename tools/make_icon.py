#!/usr/bin/env python3
"""Genera el icono de MacIsland (PNG 1024 e ICNS). Requiere Pillow."""
import os
from PIL import Image, ImageDraw, ImageFilter

S = 4096                      # se dibuja a 4x y se reduce para suavizar bordes
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources")

def rounded_mask(box, radius):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=radius, fill=255)
    return m

body = (400, 400, S - 400, S - 400)

grad = Image.new("RGB", (1, S))
for y in range(S):
    t = y / S
    grad.putpixel((0, y), (int(62 - 46 * t), int(66 - 49 * t), int(84 - 60 * t)))
base = grad.resize((S, S)).convert("RGBA")

icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow.paste((0, 0, 0, 110), (0, 50), rounded_mask(body, 740))
icon.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(60)))

tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
tile.paste(base, (0, 0), rounded_mask(body, 740))

pill = (840, 1560, S - 840, 2400)
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(glow).rounded_rectangle((pill[0], pill[1] + 90, pill[2], pill[3] + 90), 420, fill=(0, 0, 0, 170))
tile.alpha_composite(glow.filter(ImageFilter.GaussianBlur(90)))
d = ImageDraw.Draw(tile)
d.rounded_rectangle(pill, 420, fill=(0, 0, 0, 255), outline=(255, 255, 255, 38), width=10)

# Portada abstracta a la izquierda y ecualizador a la derecha
d.rounded_rectangle((1080, 1755, 1530, 2205), 130, fill=(255, 138, 76, 255))
d.ellipse((1215, 1890, 1395, 2070), fill=(255, 214, 170, 255))
for i, h in enumerate((190, 390, 270, 450, 230)):
    x = 2390 + i * 130
    d.rounded_rectangle((x, 1980 - h // 2, x + 70, 1980 + h // 2), 35, fill=(255, 255, 255, 235))

icon.alpha_composite(tile)
icon = icon.resize((1024, 1024), Image.LANCZOS)
os.makedirs(out, exist_ok=True)
icon.save(os.path.join(out, "AppIcon.png"))
icon.save(os.path.join(out, "AppIcon.icns"))
