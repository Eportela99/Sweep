#    _____
#   / ___/      _____  ___  ____
#   \__ \ | /| / / _ \/ _ \/ __ \
#  ___/ / |/ |/ /  __/  __/ /_/ /
# /____/|__/|__/\___/\___/ .___/
#                       /_/
# ──────────────────────────────────────
# Developed by Enrique P.F  ·  Sweep
# Finds and removes the files deleted apps leave behind.
# https://github.com/Eportela99/Sweep

"""Draws the Sweep app icon and writes every size Xcode needs. Requires Pillow."""
import json
import pathlib

from PIL import Image, ImageDraw, ImageFilter

S = 2048  # Drawn at twice the final size, then scaled down for smooth edges.
OUT = pathlib.Path(__file__).resolve().parent.parent / "Sweep/Assets.xcassets/AppIcon.appiconset"


def gradient(top, bottom):
    strip = Image.new("RGB", (1, S))
    for y in range(S):
        t = y / S
        strip.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return strip.resize((S, S)).convert("RGBA")


def layer():
    image = Image.new("RGBA", (S, S))
    return image, ImageDraw.Draw(image)


def main():
    # Apple's grid: an 824 pt rounded square centred on a 1024 pt canvas.
    edge, radius = 200, 370
    mask = Image.new("L", (S, S))
    ImageDraw.Draw(mask).rounded_rectangle((edge, edge, S - edge, S - edge), radius, fill=255)

    art = gradient((38, 198, 182), (14, 74, 122))

    # The clean path behind the broom.
    path, d = layer()
    d.ellipse((-420, 1180, 1900, 2900), fill=(255, 255, 255, 34))
    art = Image.alpha_composite(art, path)

    # The broom is drawn upright, then tilted around the middle.
    broom, d = layer()
    cx = S // 2
    d.rounded_rectangle((cx - 38, 300, cx + 38, 1130), 38, fill=(255, 244, 222, 255))
    d.rounded_rectangle((cx - 150, 1085, cx + 150, 1215), 44, fill=(255, 183, 77, 255))
    top, bottom, y0, y1 = 150, 330, 1235, 1600
    d.polygon([(cx - top, y0), (cx + top, y0), (cx + bottom, y1), (cx - bottom, y1)], fill=(255, 244, 222, 255))
    d.pieslice((cx - bottom, y1 - 60, cx + bottom, y1 + 60), 0, 180, fill=(255, 244, 222, 255))
    for i in (-2, -1, 0, 1, 2):
        d.line([(cx + i * 56, y0 + 70), (cx + i * 118, y1 + 70)], fill=(226, 178, 104, 255), width=20)
    broom = broom.rotate(-32, resample=Image.BICUBIC, center=(cx, 1024)).transform(
        (S, S), Image.AFFINE, (1, 0, -150, 0, 1, 20), resample=Image.BICUBIC)

    shadow = Image.new("RGBA", (S, S), (4, 34, 60, 0))
    shadow.putalpha(broom.getchannel("A").filter(ImageFilter.GaussianBlur(34)).point(lambda a: a * 2 // 5))
    art.alpha_composite(shadow, (0, 26))
    art = Image.alpha_composite(art, broom)

    # Dust flying off ahead of the bristles.
    dust, d = layer()
    for x, y, r, a in ((480, 1130, 50, 255), (395, 1330, 34, 225), (560, 930, 30, 215), (385, 1010, 22, 180)):
        d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, a))
    art = Image.alpha_composite(art, dust)

    icon = Image.new("RGBA", (S, S))
    icon.paste(art, (0, 0), mask)

    OUT.mkdir(parents=True, exist_ok=True)
    images = []
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            pixels = size * scale
            icon.resize((pixels, pixels), Image.LANCZOS).save(OUT / f"icon_{pixels}.png")
            images.append({"idiom": "mac", "size": f"{size}x{size}", "scale": f"{scale}x", "filename": f"icon_{pixels}.png"})
    (OUT / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2))


if __name__ == "__main__":
    main()
