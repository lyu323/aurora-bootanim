#!/usr/bin/env python3
"""极光开机动画帧生成器 v2（炫酷/流畅版）。

纯代码确定性绘制，无外部素材、无联网、无随机源（相位只依赖帧序号），
保证本地与 CI 逐字节一致。

v2 升级：
- 30fps（社区建议上限），part0 进场 36 帧 + part1 无缝循环 60 帧 = 96 帧
- 所有相位均为 2π 的整数倍函数 => part1 首尾严格无缝，无跳帧
- easeOutCubic 进场缓动、多层高斯辉光、多频极光丝带、粒子椭圆轨道、
  旋转晶核、脉动光环、透视网格地平线、逐字符字距淡入
- PNG 仍为 RGB 24 位，zip 仍为 ZIP_STORED（存储模式）

输出标准 bootanimation.zip：desc.txt(LF) + part0/ + part1/。
"""
import io
import math
import os
import sys
import zipfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 360, 800
FPS = 30
N_IN = 36      # part0 进场，1.2s
N_LOOP = 60    # part1 无缝循环，2.0s

# PIL 内嵌字体，保证跨环境可复现
FONT = ImageFont.load_default(size=24)
FONT_SM = ImageFont.load_default(size=14)

TAU = 2.0 * math.pi


def clamp8(a):
    return np.clip(a, 0, 255).astype(np.uint8)


def ease(x):
    x = max(0.0, min(1.0, x))
    return 1.0 - (1.0 - x) ** 3


def base(theme, ph):
    """numpy 生成流动渐变底 + 多层辉光 + 暗角。ph = 0..1 周期相位。"""
    yy = np.linspace(0.0, 1.0, H, dtype=np.float32)[:, None]
    xx = np.linspace(0.0, 1.0, W, dtype=np.float32)[None, :]
    p = ph * TAU

    # 呼吸式色相流动
    wob = 0.5 + 0.5 * np.sin(p)
    if theme == 'aurora':
        top = np.array([10 + 4 * wob, 22 + 8 * wob, 44 + 10 * wob], dtype=np.float32)
        bot = np.array([3, 9, 20], dtype=np.float32)
        tint = np.array([0.42, 0.98, 1.0], dtype=np.float32)
    elif theme == 'abyss':
        top = np.array([20 + 8 * wob, 6, 16 + 6 * wob], dtype=np.float32)
        bot = np.array([3, 2, 7], dtype=np.float32)
        tint = np.array([1.0, 0.30, 0.42], dtype=np.float32)
    else:
        top = np.array([7, 13 + 4 * wob, 20 + 4 * wob], dtype=np.float32)
        bot = np.array([2, 5, 9], dtype=np.float32)
        tint = np.array([0.45, 0.90, 0.85], dtype=np.float32)

    a = np.zeros((H, W, 3), dtype=np.float32)
    for k in range(3):
        a[:, :, k] = top[k] * (1 - yy) + bot[k] * yy

    # 三层不同半径的中心辉光，强度随相位呼吸
    for rad, amp in [(0.20, 26.0), (0.10, 20.0), (0.045, 16.0)]:
        g = np.exp(-((xx - 0.5) ** 2 / rad + (yy - 0.43) ** 2 / (rad * 0.72)))
        a += (g * amp * (0.75 + 0.25 * np.sin(p)))[:, :, None] * tint[None, None, :]

    # 斜向能量带
    band = np.sin(yy * 7.0 + p + xx * 2.4) * 2.2
    a += band[:, :, None]

    # 暗角
    v = 1.0 - 0.48 * ((xx - 0.5) ** 2 + (yy - 0.5) ** 2) * 2.2
    a *= v[:, :, None]
    return clamp8(a)


def glow_layer(theme, ph, alpha):
    """低分辨率图层画全部光效，再放大 + 轻模糊（辉光感，且生成快）。"""
    w, h = W // 3, H // 3
    layer = Image.new('RGB', (w, h), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    p = ph * TAU
    cx, cy = w / 2.0, h * 0.43

    def rgb(t):
        return tuple(int(max(0, min(255, c))) for c in t)

    # ---- 通用：透视网格地平线 ----
    horizon = h * 0.79
    grid_col = {'aurora': (16, 44, 54), 'abyss': (40, 15, 24), 'minimal': (18, 36, 42)}[theme]
    for i in range(1, 7):
        y = horizon + (h - horizon) * (i / 7.0) ** 1.7
        d.line([(0, y), (w, y)], fill=grid_col, width=1)
    for i in range(-5, 6):
        d.line([(cx + i * 9, horizon), (cx + i * 46, h)], fill=grid_col, width=1)

    if theme == 'aurora':
        # 4 条多频极光丝带，逐层描边造辉光
        cols = [(70, 245, 190), (95, 205, 255), (140, 150, 255), (200, 130, 255)]
        for k, col in enumerate(cols):
            pts = []
            for x in range(0, w + 4, 4):
                u = x / w
                y = (cy - 46 + k * 13
                     + math.sin(u * 4.6 + p + k * 0.85) * (20 - k * 2)
                     + math.sin(u * 9.2 - p * 2 + k) * 4)
                pts.append((x, y))
            for width, bright in [(7, 0.16), (4, 0.30), (2, 0.95)]:
                c = rgb(tuple(int(v * bright * (0.55 + 0.45 * alpha)) for v in col))
                d.line(pts, fill=c, width=width)
        # 粒子椭圆轨道 + 拖尾
        for i in range(46):
            a0 = i * 2.39996
            sp = 0.35 + (i % 5) * 0.13
            px = cx + math.cos(a0 + p * sp) * (w * 0.42)
            py = cy + math.sin(a0 * 1.7 + p * sp) * (h * 0.25)
            r = 1 + (i % 3) * 0.5
            c = rgb((110 + (i % 4) * 30, 220, 255))
            d.ellipse((px - r, py - r, px + r, py + r), fill=c)
            d.line([(px, py), (px - math.cos(a0 + p * sp) * 5, py - math.sin(a0 + p * sp) * 5)],
                   fill=rgb((40, 110, 150)), width=1)
        # 脉动光环
        for k in range(3):
            rr = 22 + 12 * k + 5 * math.sin(p - k * 0.6)
            cc = rgb((60 * (0.8 - k * 0.2), 200 * (0.8 - k * 0.2), 190 * (0.8 - k * 0.2)))
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360, fill=cc, width=1)
        # 旋转晶核（菱形）
        ang = p * 0.5
        r = (13 + 3 * math.sin(p * 2)) * (0.45 + 0.55 * alpha)
        poly = []
        for j in range(4):
            th = ang + j * math.pi / 2
            poly.append((cx + math.cos(th) * r * (1.6 if j % 2 == 0 else 1.0),
                         cy + math.sin(th) * r * (1.6 if j % 2 == 0 else 1.0)))
        d.polygon(poly, outline=(170, 255, 225))
        inner = [(cx + (x - cx) * 0.5, cy + (y - cy) * 0.5) for x, y in poly]
        d.polygon(inner, fill=(200, 255, 235))
        # 十字光芒
        d.line([(cx - 34, cy), (cx + 34, cy)], fill=(70, 190, 180), width=1)
        d.line([(cx, cy - 34), (cx, cy + 34)], fill=(70, 190, 180), width=1)

    elif theme == 'abyss':
        beat = max(0.0, math.sin(p * 2)) ** 8 + 0.4 * max(0.0, math.sin(p * 2 - 0.75)) ** 8
        # 暗红脉冲环
        for k in range(4):
            rr = (20 + 13 * k + 9 * beat) * (1 + 0.06 * math.sin(p + k))
            cc = rgb((150 + 60 * beat, 28 + 18 * beat, 55 + 25 * beat))
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360, fill=cc, width=2 if k < 2 else 1)
        # 血月
        r = (25 + 5 * beat) * (0.5 + 0.5 * alpha)
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(8, 3, 9), outline=rgb((225, 70, 95)), width=2)
        d.ellipse((cx - r * 0.55, cy - r * 0.7, cx + r * 0.2, cy - r * 0.2), fill=(45, 12, 24))
        # 裂隙闪电（周期性变化，首尾用整数倍频率保证无缝）
        d.line([(cx - 3, cy - 46), (cx + 3, cy - 18), (cx - 2, cy + 4),
                (cx + 4, cy + 26), (cx - 1, cy + 48)],
               fill=rgb((240 * (0.6 + 0.4 * beat), 70, 100)), width=2)
        # 灰烬雨（向上流动，周期归一）
        for i in range(38):
            a0 = i * 2.39996
            sx = (0.5 + 0.47 * math.cos(a0 + math.sin(p) * 0.15)) * w
            sy = ((i / 38.0 + ph * (1 + (i % 3) * 0.5)) % 1.0) * h
            d.line([(sx, sy), (sx - 2, sy + 10)],
                   fill=rgb((150 + (i % 4) * 15, 55, 72)), width=1)
        # 底部心跳波形
        pts = []
        for x in range(0, w + 3, 3):
            u = x / w
            y = h * 0.90 + math.sin(u * 18 + p * 2) * 3 * beat + math.sin(u * 42 - p * 4) * 2
            pts.append((x, y))
        d.line(pts, fill=(190, 55, 80), width=1)

    else:  # minimal
        # 双色渐次点亮圆环 + 粒子轨道
        r = (46 + 3 * math.sin(p)) * (0.55 + 0.45 * alpha)
        d.arc((cx - r, cy - r, cx + r, cy + r), -90, -90 + 300, fill=(110, 240, 205), width=2)
        d.arc((cx - r - 15, cy - r - 15, cx + r + 15, cy + r + 15),
              90, 90 + 240, fill=(80, 150, 205), width=1)
        d.arc((cx - r - 28, cy - r - 28, cx + r + 28, cy + r + 28),
              -180, -180 + 120 * (0.5 + 0.5 * math.sin(p)), fill=(150, 110, 220), width=1)
        for i in range(24):
            a0 = i * (TAU / 24) + p
            rad = r + 15 + (i % 3) * 12
            px = cx + math.cos(a0) * rad
            py = cy + math.sin(a0) * rad * 0.72
            d.ellipse((px - 1.4, py - 1.4, px + 1.4, py + 1.4), fill=(140, 220, 215))
        for k in range(3):
            rr = 8 + 6 * k + 3 * math.sin(p - k)
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360,
                  fill=rgb((50, 150 - k * 30, 140)), width=1)
        d.ellipse((cx - 3, cy - 3, cx + 3, cy + 3), fill=(215, 255, 240))
        # 扫描线
        sy = h * (0.12 + 0.76 * (0.5 + 0.5 * math.sin(p - 1.2)))
        d.line([(0, sy), (w, sy)], fill=(35, 95, 100), width=1)

    return layer.resize((W, H), Image.BILINEAR).filter(ImageFilter.GaussianBlur(1.1))


def label(theme, alpha):
    """逐字符字距 + 淡入的标题层（黑底，屏幕混合叠加）。"""
    txt = {'aurora': 'A U R O R A', 'abyss': 'K S U Y U', 'minimal': 'AURORA BOOT'}[theme]
    col = {'aurora': (160, 240, 220), 'abyss': (205, 115, 130), 'minimal': (150, 210, 195)}[theme]
    layer = Image.new('RGB', (W, 120), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    a = max(0.12, alpha)
    c = tuple(int(v * a) for v in col)
    # 居中逐字符绘制
    widths = [d.textlength(ch, font=FONT) for ch in txt]
    total = sum(widths) + 6 * (len(txt) - 1)
    x = (W - total) / 2
    for ch, cw in zip(txt, widths):
        if ch != ' ':
            d.text((x, 16), ch, font=FONT, fill=c)
        x += cw + 6
    sub = {'aurora': 'BOOT  ANIMATION  /  30 FPS',
           'abyss': 'BOOT  ANIMATION  /  30 FPS',
           'minimal': 'BOOT  ANIMATION  /  30 FPS'}[theme]
    sw = d.textlength(sub, font=FONT_SM)
    d.text(((W - sw) / 2, 62), sub, font=FONT_SM,
           fill=tuple(int(v * a * 0.55) for v in col))
    # 细分隔线
    d.line([(W * 0.32, 92), (W * 0.68, 92)], fill=tuple(int(v * a * 0.5) for v in col), width=1)
    return layer


def frame(theme, idx, total, loop):
    if loop:
        ph = idx / total                      # 周期相位：首尾严格连续
        alpha = 1.0
    else:
        ph = idx / max(1, total - 1)
        alpha = ease(ph * 1.7)
    a = np.asarray(base(theme, ph), dtype=np.float32)
    b = np.asarray(glow_layer(theme, ph, alpha), dtype=np.float32)
    # 屏幕混合，避免叠加过曝
    a = 255 - (255 - a) * (255 - b) / 255.0
    lb = np.asarray(label(theme, alpha), dtype=np.float32)
    y0 = H - 130
    # 文字区上方渐入暗化带：压住透视网格与能量带，让标题干净可读
    ramp = np.linspace(1.0, 0.34, 46, dtype=np.float32)[:, None, None]
    a[y0 - 46:y0, :, :] *= ramp
    a[y0:y0 + 120, :, :] *= 0.34
    a[y0:y0 + 120, :, :] = 255 - (255 - a[y0:y0 + 120, :, :]) * (255 - lb) / 255.0
    return Image.fromarray(clamp8(a), 'RGB')


def build(theme, out):
    os.makedirs(os.path.dirname(out) or '.', exist_ok=True)
    desc = "%d %d %d\np 1 0 part0\np 0 0 part1\n" % (W, H, FPS)
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED) as z:
        z.writestr('desc.txt', desc.encode('ascii'))
        for part, n, loop in [('part0', N_IN, False), ('part1', N_LOOP, True)]:
            for i in range(n):
                buf = io.BytesIO()
                frame(theme, i, n, loop).save(buf, format='PNG', optimize=False, compress_level=6)
                z.writestr('%s/%05d.png' % (part, i), buf.getvalue())
    print('%-8s -> %s  %d bytes' % (theme, out, os.path.getsize(out)))


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else 'out'
    for th in ('aurora', 'abyss', 'minimal'):
        build(th, os.path.join(outdir, 'bootanimation-%s.zip' % th))
