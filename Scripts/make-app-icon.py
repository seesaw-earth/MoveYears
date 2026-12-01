#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""MoveYears · 常动 app icon: a person walking upright with a steady stride, on a ground line, over vermilion — the
colour of a seal's ink, and of Exercise in the app (MoveWell/App/UX/UXTokens.swift: uxExercise, 0xB5360E): the icon is the
stamp a person puts on a day they moved. (Until 2026-11-29 it was MoveWell's sage green.) The file keeps its name.

Drawn at 4096 px and downsampled to 1024 px (opaque RGB, as the App Store requires).
Usage: python3 Scripts/make-app-icon.py MoveWell/Assets.xcassets/AppIcon.appiconset/MoveWell-AppIcon-1024.png [preview.png]  (needs Pillow)
"""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

S = 4096
OUT = 1024
img = Image.new('RGB', (S, S))
d = ImageDraw.Draw(img)

# Background: vertical gradient around the vermilion (0xB5360E), a little lighter at the top.
top, bottom = (0xC8481C), (0xA02C08)
def rgb(h): return ((h >> 16) & 255, (h >> 8) & 255, h & 255)
t0, t1 = rgb(top), rgb(bottom)
for y in range(S):
    a = y / (S - 1)
    c = tuple(round(t0[i] * (1 - a) + t1[i] * a) for i in range(3))
    d.line([(0, y), (S, y)], fill=c)

# A soft sun-like disc behind the figure (warm, calm).
glow = Image.new('L', (S, S), 0)
gd = ImageDraw.Draw(glow)
cx, cy, r = S * 0.50, S * 0.46, S * 0.34
gd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=46)
glow = glow.filter(ImageFilter.GaussianBlur(S * 0.01))
img.paste(Image.new('RGB', (S, S), (0xF3, 0xEC, 0xE2)), (0, 0), glow)

white = (0xFB, 0xF8, 0xF4)
W = int(S * 0.072)          # limb thickness

def limb(p, q, w=W):
    """A capsule from p to q (a polygon with round caps): clean joints at any angle."""
    (x0, y0), (x1, y1) = p, q
    dx, dy = x1 - x0, y1 - y0
    n = math.hypot(dx, dy) or 1.0
    ox, oy = -dy / n * w / 2, dx / n * w / 2
    d.polygon([(x0 + ox, y0 + oy), (x1 + ox, y1 + oy), (x1 - ox, y1 - oy), (x0 - ox, y0 - oy)], fill=white)
    for (x, y) in (p, q):
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=white)

def P(x, y): return (S * x, S * y)

# Figure walking to the right, upright trunk, heel strike in front, push-off behind.
head = P(0.540, 0.205); hr = S * 0.070
neck = P(0.528, 0.345)
hip = P(0.500, 0.560)
# arms: opposite swing to the legs
shoulder = P(0.526, 0.370)
elbowF = P(0.590, 0.455); handF = P(0.640, 0.535)
elbowB = P(0.462, 0.455); handB = P(0.415, 0.530)
# legs: heel strike in front, push-off behind
kneeF = P(0.570, 0.670); ankleF = P(0.630, 0.785); toeF = P(0.690, 0.790)
kneeB = P(0.450, 0.675); ankleB = P(0.385, 0.775); toeB = P(0.430, 0.800)

d.ellipse([head[0] - hr, head[1] - hr, head[0] + hr, head[1] + hr], fill=white)
limb(shoulder, elbowB); limb(elbowB, handB)
limb(hip, kneeB); limb(kneeB, ankleB); limb(ankleB, toeB, int(W * 0.85))
limb(neck, hip, int(W * 1.3))          # trunk
limb(hip, kneeF); limb(kneeF, ankleF); limb(ankleF, toeF, int(W * 0.85))
limb(shoulder, elbowF); limb(elbowF, handF)

# Ground line with rounded ends.
gy = S * 0.872
limb((S * 0.24, gy), (S * 0.76, gy), int(S * 0.022))

icon = img.resize((OUT, OUT), Image.LANCZOS)
icon.save(sys.argv[1], optimize=True)
if len(sys.argv) > 2:
    # Preview: the icon at home-screen sizes with the iOS corner mask, on light and dark.
    prev = Image.new('RGB', (900, 330), (240, 240, 240))
    x = 20
    for size in (180, 120, 80, 58, 40):
        m = Image.new('L', (size, size), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], radius=size * 0.225, fill=255)
        small = icon.resize((size, size), Image.LANCZOS)
        prev.paste(small, (x, 20), m)
        dark = Image.new('RGB', (size + 20, size + 20), (20, 20, 20))
        prev.paste(dark, (x - 10, 210 - 10))
        prev.paste(small, (x, 210 - 10 + 10 - 10 + 10), m)
        x += size + 40
    prev.save(sys.argv[2])
