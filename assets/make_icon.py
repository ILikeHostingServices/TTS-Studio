#!/usr/bin/env python3
#
# make_icon.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Regenerates icon.ico and icon.png from code. Needs Pillow (developers only).

from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
S = 1024
BG_TOP, BG_BOTTOM = (37, 99, 235), (30, 58, 138)
WHITE, ACCENT = (255, 255, 255), (245, 158, 11)


def px(fraction):
    return int(round(fraction * S))


def draw_master():
    gradient = Image.new("RGBA", (S, S))
    draw = ImageDraw.Draw(gradient)
    for y in range(S):
        t = y / (S - 1)
        draw.line([(0, y), (S, y)], fill=tuple(
            int(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)) + (255,))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=px(0.22), fill=255)
    image = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    image.paste(gradient, (0, 0), mask)
    draw = ImageDraw.Draw(image)
    # A waveform: the middle bar is the amber accent
    for index, height in enumerate((0.18, 0.36, 0.60, 0.42, 0.24)):
        x = 0.19 + index * 0.14
        draw.rounded_rectangle([px(x), px(0.5 - height / 2), px(x + 0.07), px(0.5 + height / 2)],
                               radius=px(0.035), fill=ACCENT if index == 2 else WHITE)
    return image


def main():
    master = draw_master()
    master.resize((256, 256), Image.LANCZOS).save(HERE / "icon.png")
    master.resize((256, 256), Image.LANCZOS).save(
        HERE / "icon.ico", sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])


if __name__ == "__main__":
    main()
