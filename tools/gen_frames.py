#!/usr/bin/env python3
"""极光开机动画帧生成器：纯代码确定性绘制，无外部素材、无联网、无第三方二进制。

输出标准 bootanimation.zip：desc.txt(LF) + part0/ + part1/，PNG 为 RGB 24 位，
整个 zip 使用 ZIP_STORED（存储模式，社区/AOSP 规范要求，压缩会导致开机读取失败）。
"""
import math
import os
import sys
import zipfile
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 540, 1200
FPS = 24
N_IN = 36      # part0 进场帧数（1.5s）
N_LOOP = 24    # part1 循环帧数（1.0s，首尾无缝）

# 用 PIL 内嵌字体，保证本地与 CI 生成逐字节一致（可复现构建）
FONT = ImageFont.load_default(size=26)


def clr(c):
    return (max(0, min(255, int(c[0]))), max(0, min(255, int(c[1]))), max(0, min(255, int(c[2]))))


def base(theme, t):
    """numpy 生成渐变底。t 为 0..1 的循环相位。"""
    yy = np.linspace(0.0, 1.0, H, dtype=np.float32)[:, None]
    xx = np.linspace(0.0, 1.0, W, dtype=np.float32)[None, :]
    if theme == 'aurora':
        top, bot = (11, 24, 42), (4, 12, 22)
        glow = np.exp(-((xx - 0.5) ** 2 / 0.16 + (yy - 0.42) ** 2 / 0.12)) * 26
        band = np.sin(yy * 7.0 + t * 6.283 + xx * 2.0) * 7
    elif theme == 'abyss':
        top, bot = (18, 6, 12), (3, 2, 6)
        glow = np.exp(-((xx - 0.5) ** 2 / 0.12 + (yy - 0.46) ** 2 / 0.09)) * 34
        band = np.sin(yy * 5.0 - t * 6.283) * 4
    else:  # minimal
        top, bot = (8, 14, 20), (3, 6, 10)
        glow = np.exp(-((xx - 0.5) ** 2 / 0.2 + (yy - 0.5) ** 2 / 0.2)) * 12
        band = 0
    a = np.zeros((H, W, 3), dtype=np.float32)
    for k in range(3):
        a[:, :, k] = top[k] * (1 - yy) + bot[k] * yy
    a += glow[:, :, None] * np.array([0.45, 0.95, 1.0] if theme != 'abyss' else [1.0, 0.35, 0.4],
                                    dtype=np.float32)[None, None, :]
    a += band[:, :, None] if isinstance(band, np.ndarray) else band
    # 暗角
    v = 1.0 - 0.55 * ((xx - 0.5) ** 2 + (yy - 0.5) ** 2) * 2.2
    a *= v[:, :, None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), 'RGB')


def overlay(theme, phase, alpha):
    """在低分辨率图层画光效再放大，GaussianBlur 只作用于小图，保证生成速度。"""
    w, h = W // 3, H // 3
    layer = Image.new('RGB', (w, h), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    p = phase * 2 * math.pi
    cx, cy = w / 2, h * 0.44

    if theme == 'aurora':
        # 两条极光丝带
        for k, (col, amp, off) in enumerate([((90, 240, 190), 26, 0.0), ((110, 190, 255), 20, 1.7)]):
            pts = []
            for x in range(0, w + 6, 6):
                y = cy - 30 + math.sin(x / w * 4.2 + p + off) * amp * (0.7 + 0.3 * math.sin(p / 2 + k))
                pts.append((x, y))
            d.line(pts, fill=col, width=max(2, int(4 * alpha)))
        # 晶核菱形
        r = (10 + 4 * math.sin(p)) * (0.4 + 0.6 * alpha)
        c = (150, 255, 225)
        d.polygon([(cx, cy - r * 1.6), (cx + r, cy), (cx, cy + r * 1.6), (cx - r, cy)], outline=c, width=2)
        d.polygon([(cx, cy - r * 0.8), (cx + r * 0.5, cy), (cx, cy + r * 0.8), (cx - r * 0.5, cy)], fill=c)
        # 星点
        for i in range(14):
            a2 = p * 0.4 + i * 1.37
            sx = (0.5 + 0.42 * math.cos(a2)) * w
            sy = (0.5 + 0.4 * math.sin(a2 * 1.3)) * h
            d.ellipse((sx - 1, sy - 1, sx + 1, sy + 1), fill=(190, 230, 255))
    elif theme == 'abyss':
        beat = max(0.0, math.sin(p)) ** 6 + 0.35 * max(0.0, math.sin(p - 0.7)) ** 6
        r = 24 + 7 * beat
        for i in range(3, 0, -1):
            d.ellipse((cx - r * i / 2, cy - r * i / 2, cx + r * i / 2, cy + r * i / 2),
                      outline=clr((120 + 40 * beat, 30, 60)), width=2)
        d.ellipse((cx - r / 2, cy - r / 2, cx + r / 2, cy + r / 2), fill=(6, 3, 8), outline=(220, 70, 95), width=2)
        # 灰烬雨
        for i in range(22):
            a2 = i * 2.399
            sx = (0.5 + 0.48 * math.cos(a2 + p * 0.12)) * w
            sy = ((i / 22.0 + phase * 0.6) % 1.0) * h
            d.line((sx, sy, sx - 2, sy + 9), fill=(150, 60, 75), width=1)
        # 裂隙
        d.line([(cx - 3, cy - 34), (cx + 2, cy - 12), (cx - 2, cy + 8), (cx + 3, cy + 32)],
               fill=(235, 80, 105), width=2)
    else:  # minimal
        r = 42 + 3 * math.sin(p)
        d.arc((cx - r, cy - r, cx + r, cy + r), start=-90, end=-90 + 360 * (0.25 + 0.75 * alpha),
              fill=(120, 235, 200), width=2)
        d.arc((cx - r - 12, cy - r - 12, cx + r + 12, cy + r + 12), start=90, end=90 + 260 * alpha,
              fill=(90, 150, 190), width=1)
        d.ellipse((cx - 3, cy - 3, cx + 3, cy + 3), fill=(200, 250, 235))
    return layer.resize((W, H), Image.BILINEAR).filter(ImageFilter.GaussianBlur(1.2))


def label(theme, alpha):
    txt = {'aurora': 'A U R O R A', 'abyss': 'K S U Y U', 'minimal': 'AURORA  BOOT'}[theme]
    col = {'aurora': (150, 230, 215), 'abyss': (190, 110, 125), 'minimal': (140, 200, 190)}[theme]
    layer = Image.new('RGB', (W, 160), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    try:
        box = d.textbbox((0, 0), txt, font=FONT)
        tw = box[2] - box[0]
    except Exception:
        tw = len(txt) * 14
    d.text(((W - tw) / 2, 26), txt, font=FONT, fill=tuple(int(c * max(0.15, alpha)) for c in col))
    return layer


def frame(theme, idx, total, loop):
    if loop:
        phase = idx / total                      # 周期函数保证首尾无缝
        alpha = 1.0
    else:
        phase = idx / max(1, total - 1)
        alpha = min(1.0, phase * 1.6)
    img = base(theme, phase)
    ov = overlay(theme, phase, alpha)
    # 屏幕混合，避免叠加过曝
    a = np.asarray(img, dtype=np.float32)
    b = np.asarray(ov, dtype=np.float32)
    a = 255 - (255 - a) * (255 - b) / 255.0
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), 'RGB')
    lb = label(theme, alpha)
    # 文字层为黑底，用屏幕混合叠上去
    la = np.asarray(lb, dtype=np.float32)
    tail = a[H - 170:H - 10, :, :]
    a[H - 170:H - 10, :, :] = 255 - (255 - tail) * (255 - la) / 255.0
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), 'RGB')


def build(theme, out):
    os.makedirs(os.path.dirname(out), exist_ok=True)
    desc = "540 1200 24\np 1 0 part0\np 0 0 part1\n"
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED) as z:
        z.writestr('desc.txt', desc.encode('ascii'))
        for part, n, loop in [('part0', N_IN, False), ('part1', N_LOOP, True)]:
            for i in range(n):
                im = frame(theme, i, n, loop)
                import io
                buf = io.BytesIO()
                im.save(buf, format='PNG', optimize=False, compress_level=6)
                z.writestr('%s/%05d.png' % (part, i), buf.getvalue())
    print(theme, '->', out, os.path.getsize(out), 'bytes')


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else 'out'
    for th in ('aurora', 'abyss', 'minimal'):
        build(th, os.path.join(outdir, 'bootanimation-%s.zip' % th))
