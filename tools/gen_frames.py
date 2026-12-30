#!/usr/bin/env python3
"""极光开机动画帧生成器 v1.7.0（精细化 + 更顺滑）。

纯代码确定性绘制，无外部素材、无联网、无随机源（相位只依赖帧序号），
帧内容完全一致；PNG 编码字节依赖 Pillow 版本，发布以 CI 的 SHA256SUMS 为准。

规格：360x800 / 30fps / 96 帧（part0 进场 36 + part1 无缝循环 60）
- 所有相位均为 2π 整数倍周期函数 ⇒ part1 首尾严格连续，零跳帧
- 进场 easeOutCubic + 能量汇聚 + 中心光爆
- 分层渲染：numpy 径向辉光底 → 低分辨率光效层（放大+模糊，辉光）
  → 全分辨率 HUD 细线层（清晰） → 逐字符字距淡入标题
- 加性/屏幕混合，避免过曝；PNG 仍 RGB 24 位，zip 仍 ZIP_STORED
- v1.6.0：所有循环相位严格为 2π 整数倍（首尾逐像素一致，由 check_safety.py 断言）；
  提亮底色与中心辉光、收浅暗角；新增宽幅极光绸带、镜头色散环、透视网格地平线；
  HUD 细线加粗到 2px、标题/副标题字号加大，放大到高分屏后更清晰醒目
- v1.7.0 精细化：沿路径流光点、低亮度星尘、逐字符错峰亮度波、HUD 实时读数、
  柔和心跳包络与三段渐隐拖尾；所有新增相位仍为 2π 整数倍，循环逐像素无缝

四套共用同一套电影级管线，配色与几何母题不同：
  aurora  极光核心：青蓝紫 / 双螺旋能量流 / 六边晶核 / 极光绸带
  abyss   深渊脉冲：暗红金 / 心跳脉冲 / 破碎环 / 灰烬与裂隙
  minimal 新星诞生：冷白金 / 射线星爆 / 同心冲击波 / 轨道粒子
  nebula  星云涡旋：紫粉青 / 三条对数螺旋臂 / 涡旋吸积环 / 46 星团闪烁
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
N_IN = 36      # part0 进场 1.2s
N_LOOP = 60    # part1 无缝循环 2.0s

FONT = ImageFont.load_default(size=28)
FONT_SM = ImageFont.load_default(size=16)
TAU = 2.0 * math.pi

# 主题调色（RGB 0..255）
TH = {
    'aurora': dict(top=(9, 22, 44), bot=(2, 7, 16),
                   c1=(90, 245, 200), c2=(100, 190, 255), c3=(175, 135, 255),
                   hot=(220, 255, 240), txt=(150, 240, 220), label='A U R O R A',
                   sub='AURORA  CORE  /  30 FPS'),
    'abyss': dict(top=(24, 7, 14), bot=(3, 2, 7),
                  c1=(255, 80, 105), c2=(255, 150, 70), c3=(190, 55, 130),
                  hot=(255, 225, 200), txt=(230, 125, 140), label='K S U Y U',
                  sub='ABYSS  PULSE  /  30 FPS'),
    'minimal': dict(top=(8, 16, 26), bot=(2, 5, 10),
                    c1=(235, 250, 255), c2=(110, 220, 235), c3=(255, 200, 130),
                    hot=(255, 255, 255), txt=(170, 225, 235), label='AURORA BOOT',
                    sub='NOVA  GENESIS  /  30 FPS'),
    'nebula': dict(top=(16, 10, 38), bot=(3, 4, 14),
                   c1=(255, 120, 200), c2=(120, 150, 255), c3=(120, 245, 230),
                   hot=(255, 235, 250), txt=(215, 160, 245), label='N E B U L A',
                   sub='NEBULA  VORTEX  /  30 FPS'),
}


def clamp8(a):
    return np.clip(a, 0, 255).astype(np.uint8)


def ease(x):
    x = max(0.0, min(1.0, x))
    return 1.0 - (1.0 - x) ** 3


def rgb(t, k=1.0):
    return tuple(int(max(0, min(255, c * k))) for c in t)


def base(theme, ph, intro):
    """numpy 渐变底 + 多层呼吸径向辉光 + 暗角。"""
    T = TH[theme]
    yy = np.linspace(0.0, 1.0, H, dtype=np.float32)[:, None]
    xx = np.linspace(0.0, 1.0, W, dtype=np.float32)[None, :]
    p = ph * TAU
    wob = 0.5 + 0.5 * np.sin(p)
    top = np.array(T['top'], dtype=np.float32) * (0.92 + 0.18 * wob)
    bot = np.array(T['bot'], dtype=np.float32)
    a = np.zeros((H, W, 3), dtype=np.float32)
    for k in range(3):
        a[:, :, k] = top[k] * (1 - yy) + bot[k] * yy

    cx, cy = 0.5, 0.44
    d2 = (xx - cx) ** 2 + (yy - cy) ** 2
    # 三层不同半径的中心辉光，轻柔，不引入噪点
    for rad, amp, tint in [(0.16, 58, T['c1']), (0.065, 68, T['c2']), (0.018, 62, T['hot'])]:
        g = np.exp(-d2 / rad) * amp * (0.72 + 0.28 * np.sin(p))
        a += g[:, :, None] * np.array(tint, dtype=np.float32)[None, None, :] / 255.0
    # 斜向能量带（低频，PNG 友好）
    a += (np.sin(yy * 7.0 + p + xx * 2.4) * 3.4)[:, :, None]
    # 进场时整体压暗再抬起
    a *= (0.45 + 0.55 * intro)
    v = 1.0 - 0.32 * ((xx - 0.5) ** 2 + (yy - 0.5) ** 2) * 2.2
    a *= v[:, :, None]
    return clamp8(a)


def glow_layer(theme, ph, intro):
    """低分辨率画全部柔和光效，放大+模糊 → 辉光感，且生成快。"""
    T = TH[theme]
    w, h = W // 2, H // 2
    L = Image.new('RGB', (w, h), (0, 0, 0))
    d = ImageDraw.Draw(L)
    p = ph * TAU
    cx, cy = w / 2.0, h * 0.44
    c1, c2, c3, hot = T['c1'], T['c2'], T['c3'], T['hot']

    # ---- 共通：中心光爆（进场） + 周期脉冲 ----
    burst = max(0.0, 1.0 - intro) if intro < 1 else 0.12 * (0.5 + 0.5 * np.sin(p * 2))
    if burst > 0.01:
        r = (18 + 120 * (1 - intro)) if intro < 1 else (30 + 6 * np.sin(p * 2))
        for i in range(4, 0, -1):
            d.ellipse((cx - r * i / 4, cy - r * i / 4, cx + r * i / 4, cy + r * i / 4),
                      fill=rgb(hot, 0.10 * burst * (5 - i)))

    # ---- 共通：同心冲击波（周期函数，首尾无缝） ----
    for k in range(3):
        q = (ph * 2 + k / 3.0) % 1.0
        rr = 18 + q * (w * 0.62)
        alpha = (1 - q) ** 1.6
        col = [c1, c2, c3][k]
        d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360,
              fill=rgb(col, 0.30 * alpha), width=2)

    # ---- 共通：能量汇聚粒子（进场从外向内，循环时做轨道） ----
    n = 52
    for i in range(n):
        a0 = i * 2.399963
        spd = 1.0 + (i % 3)
        if intro < 1:
            rad = (0.46 - 0.34 * intro) * w * (0.55 + 0.45 * (0.5 + 0.5 * np.sin(a0 * 3)))
            ang = a0 + p * 0.5
        else:
            rad = (0.16 + 0.30 * (0.5 + 0.5 * np.sin(a0 * 2 + p * spd))) * w
            ang = a0 + p * spd
        px = cx + np.cos(ang) * rad
        py = cy + np.sin(ang) * rad * 0.78
        col = [c1, c2, c3, hot][i % 4]
        rr = 1.0 + (i % 3) * 0.55
        d.ellipse((px - rr, py - rr, px + rr, py + rr), fill=rgb(col, 0.85))
        # 三段渐隐拖尾（沿切线），消除单段硬边、运动更顺滑
        tx, ty = np.sin(ang) * 3.4, -np.cos(ang) * 3.4
        for seg, br in [(1, 0.34), (2, 0.18), (3, 0.08)]:
            x0, y0 = px + tx * (seg - 1), py + ty * (seg - 1)
            d.line([(x0, y0), (x0 + tx, y0 + ty)], fill=rgb(col, br), width=1)

    if theme == 'aurora':
        # 宽幅极光绸带：4 条低频弯曲色带，低亮度大面积铺陈（放大后依然醒目）
        for k, col in enumerate([c1, c3, c2, hot]):
            pts = []
            for x in range(0, w + 4, 4):
                u = x / w
                y = cy - 62 + k * 34 + np.sin(u * 5.2 + p + k * 1.3) * 22 \
                    + np.sin(u * 2.3 - p * 2 + k) * 12
                pts.append((x, y))
            for width, br in [(22, 0.055), (12, 0.10)]:
                d.line(pts, fill=rgb(col, br * (0.4 + 0.6 * intro)), width=width)
        # 双螺旋能量流（上下缠绕，带辉光三重描边）
        for k, col in enumerate([c1, c2, c3]):
            pts = []
            for x in range(0, w + 3, 3):
                u = x / w
                y = cy - 30 + k * 22 + np.sin(u * 7.0 + p * (1 if k % 2 == 0 else -1) + k * 2.1) * (16 - k * 3) \
                    + np.sin(u * 13.0 - p * 2) * 4
                pts.append((x, y))
            for width, br in [(9, 0.16), (5, 0.38), (2, 1.0)]:
                d.line(pts, fill=rgb(col, br * (0.45 + 0.55 * intro)), width=width)
            # 沿螺旋运行的流光点：速度整数倍周期，首尾严格回到原位
            for s in range(3):
                u = (s / 3.0 + ph * (1 if k % 2 == 0 else 1)) % 1.0
                x = u * w
                y = cy - 30 + k * 22 + np.sin(u * 7.0 + p * (1 if k % 2 == 0 else -1) + k * 2.1) * (16 - k * 3) \
                    + np.sin(u * 13.0 - p * 2) * 4
                d.ellipse((x - 2.6, y - 2.6, x + 2.6, y + 2.6), fill=rgb(hot, 0.55))
                d.ellipse((x - 5, y - 5, x + 5, y + 5), outline=rgb(col, 0.35), width=1)
        # 六边晶核（旋转 + 双层）
        ang = p
        r = (13 + 3 * np.sin(p * 2)) * (0.45 + 0.55 * intro)
        for scale, col, wid in [(1.7, c2, 2), (1.0, hot, 2), (0.5, c1, 1)]:
            poly = [(cx + np.cos(ang + j * TAU / 6) * r * scale,
                     cy + np.sin(ang + j * TAU / 6) * r * scale) for j in range(6)]
            d.polygon(poly, outline=rgb(col, 0.9))
        # 十字光芒
        ln = 40 * (0.5 + 0.5 * np.sin(p))
        d.line([(cx - ln, cy), (cx + ln, cy)], fill=rgb(hot, 0.35), width=1)
        d.line([(cx, cy - ln), (cx, cy + ln)], fill=rgb(hot, 0.35), width=1)

    elif theme == 'abyss':
        beat = np.exp(3.2 * (np.cos(p * 2) - 1)) + 0.42 * np.exp(3.2 * (np.cos(p * 2 - 0.8) - 1))
        # 破碎脉冲环：分段圆弧，随心跳胀缩
        for k in range(3):
            rr = 26 + 18 * k + 9 * beat
            for s in range(6):
                a1 = p * (1 if k % 2 == 0 else -1) + s * TAU / 6
                d.arc((cx - rr, cy - rr, cx + rr, cy + rr),
                      int(np.degrees(a1)), int(np.degrees(a1 + 0.72)),
                      fill=rgb([c1, c2, c3][k], 0.55 + 0.35 * beat), width=2)
        # 血月核心
        r = (22 + 6 * beat) * (0.5 + 0.5 * intro)
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=rgb((12, 3, 8)), outline=rgb(c1, 0.95), width=2)
        d.ellipse((cx - r * 0.6, cy - r * 0.7, cx + r * 0.25, cy - r * 0.15), fill=rgb(c2, 0.28))
        # 裂隙闪电（整数倍频率，首尾无缝）
        j = np.sin(p * 2) * 3
        d.line([(cx - 4, cy - 48), (cx + 3 + j, cy - 18), (cx - 3, cy + 2),
                (cx + 4 - j, cy + 24), (cx - 2, cy + 48)], fill=rgb(hot, 0.75), width=2)
        # 灰烬上升
        for i in range(30):
            a0 = i * 2.399963
            sx = (0.5 + 0.47 * np.cos(a0 + np.sin(p) * 0.12)) * w
            sy = ((i / 30.0 + ph * (1 + (i % 3))) % 1.0) * h
            d.line([(sx, sy), (sx - 2, sy - 8)], fill=rgb(c1, 0.32), width=1)
        # 底部心跳波形
        pts = [(x, h * 0.90 + np.sin(x / w * 18 + p * 2) * 3 * beat
                + np.sin(x / w * 42 - p * 4) * 1.5) for x in range(0, w + 3, 3)]
        d.line(pts, fill=rgb(c1, 0.75), width=1)

    elif theme == 'nebula':
        # 三条对数螺旋星云臂（旋转 + 呼吸，整数倍周期保证无缝）
        for k, col in enumerate([c1, c2, c3]):
            pts = []
            for j in range(42):
                u = j / 41.0
                a1 = u * 4.2 + k * TAU / 3 + p * (1 if k % 2 == 0 else -1)
                r = (6 + u * 78) * (0.86 + 0.14 * np.sin(p * 2 + k))
                pts.append((cx + np.cos(a1) * r, cy + np.sin(a1) * r * 0.72))
            for width, br in [(9, 0.13), (4, 0.34), (2, 0.95)]:
                d.line(pts, fill=rgb(col, br * (0.5 + 0.5 * intro)), width=width)
            # 臂上滑动的凝聚光点
            for s in range(2):
                u = (s / 2.0 + ph) % 1.0
                a1 = u * 4.2 + k * TAU / 3 + p * (1 if k % 2 == 0 else -1)
                r = (6 + u * 78) * (0.86 + 0.14 * np.sin(p * 2 + k))
                bx, by = cx + np.cos(a1) * r, cy + np.sin(a1) * r * 0.72
                d.ellipse((bx - 2.2, by - 2.2, bx + 2.2, by + 2.2), fill=rgb(hot, 0.62))
        # 涡旋吸积环（多段弧，半径随相位收缩又张开）
        for k in range(4):
            rr = (24 + 14 * k) * (0.8 + 0.2 * np.sin(p - k * 0.7))
            a1 = np.degrees(p * (1 if k % 2 == 0 else -1) + k * 1.4)
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), a1, a1 + 250,
                  fill=rgb([c1, c2, c3, hot][k], 0.55), width=2)
        # 星团闪烁（位置固定、亮度 2π 周期，不跳帧）
        for i in range(46):
            a0 = i * 2.399963
            rad = (0.10 + 0.46 * ((i * 37 % 97) / 97.0)) * w
            px = cx + np.cos(a0 + p) * rad
            py = cy + np.sin(a0 + p) * rad * 0.78
            br = 0.30 + 0.70 * (0.5 + 0.5 * np.sin(p * (1 + i % 3) + a0 * 4))
            col = [c1, c2, c3, hot][i % 4]
            rr = 0.8 + (i % 4) * 0.45
            d.ellipse((px - rr, py - rr, px + rr, py + rr), fill=rgb(col, br))
        # 核心双极喷流
        ln = 34 * (0.6 + 0.4 * np.sin(p))
        d.line([(cx, cy - ln), (cx, cy + ln)], fill=rgb(hot, 0.55), width=2)
        d.ellipse((cx - 6, cy - 6, cx + 6, cy + 6), fill=rgb(hot, 0.9))

    else:  # minimal / 新星
        # 射线星爆（24 道，长度随相位周期变化）
        for i in range(24):
            a1 = i * TAU / 24 + p
            ln = (26 + 20 * (0.5 + 0.5 * np.sin(p * 2 + i * 0.7))) * (0.5 + 0.5 * intro)
            d.line([(cx + np.cos(a1) * 16, cy + np.sin(a1) * 16),
                    (cx + np.cos(a1) * (16 + ln), cy + np.sin(a1) * (16 + ln))],
                   fill=rgb([c1, c2, c3][i % 3], 0.42), width=2)
        # 同心细环 + 轨道粒子
        for k in range(3):
            rr = 30 + 16 * k + 3 * np.sin(p - k)
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360,
                  fill=rgb([c1, c2, c3][k], 0.55), width=1)
        d.ellipse((cx - 4, cy - 4, cx + 4, cy + 4), fill=rgb(hot))
        # 水平扫描光带
        sy = h * (0.12 + 0.76 * (0.5 + 0.5 * np.sin(p - 1.2)))
        d.line([(0, sy), (w, sy)], fill=rgb(c2, 0.30), width=2)

    # ---- 共通：低亮度星尘微粒（大面积细密质感，整数倍相位保证无缝） ----
    for i in range(64):
        a0 = i * 2.399963
        rad = (0.08 + 0.92 * (((i * 61) % 101) / 101.0)) * w * 0.62
        sx = cx + np.cos(a0 + p * (i % 2 + 1)) * rad
        sy = cy + np.sin(a0 + p * (i % 2 + 1)) * rad * 0.86
        br = 0.10 + 0.16 * (0.5 + 0.5 * np.sin(p * (1 + i % 3) + a0))
        d.point((sx, sy), fill=rgb([c1, c2, c3][i % 3], br))

    # ---- 共通：变形镜头炫光（水平长条 + 斜向光晕），随脉冲呼吸 ----
    flare = 0.45 + 0.55 * max(0.0, np.sin(p * 2))
    for width, br in [(7, 0.07), (3, 0.16), (1, 0.55)]:
        d.line([(0, cy), (w, cy)], fill=rgb(c2, br * flare * 0.34), width=width)
    for k in range(3):
        a1 = p + k * 2.1
        ln = w * (0.28 + 0.12 * np.sin(p + k))
        x2, y2 = cx + np.cos(a1) * ln, cy + np.sin(a1) * ln * 0.32
        d.line([(cx, cy), (x2, y2)], fill=rgb([c1, c2, c3][k], 0.14 * flare), width=2)
    # 色散边缘：c3/c2 双色偏移细环，制造镜头色差的高级感
    er = 20 + 4 * flare
    d.arc((cx - er - 3, cy - er - 3, cx + er - 1, cy + er - 1), 0, 360,
          fill=rgb(c3, 0.22 * flare), width=1)
    d.arc((cx - er + 1, cy - er + 1, cx + er + 3, cy + er + 3), 0, 360,
          fill=rgb(c2, 0.22 * flare), width=1)
    # 高亮核心点
    cr = 3 + 2 * flare
    d.ellipse((cx - cr, cy - cr, cx + cr, cy + cr), fill=rgb(hot, 0.9))

    return L.resize((W, H), Image.BILINEAR).filter(ImageFilter.GaussianBlur(0.95))


def hud_layer(theme, ph, intro, loop):
    """全分辨率清晰 HUD 细线层：刻度环、进度弧、角标、分隔线。"""
    T = TH[theme]
    L = Image.new('RGB', (W, H), (0, 0, 0))
    d = ImageDraw.Draw(L)
    p = ph * TAU
    cx, cy = W / 2.0, H * 0.44
    c1, c2 = T['c1'], T['c2']

    # 外圈刻度环（旋转，整数倍周期）
    R = 116
    d.arc((cx - R, cy - R, cx + R, cy + R), -90, -90 + 300, fill=rgb(c1, 0.34), width=2)
    for i in range(36):
        a1 = -np.pi / 2 + i * TAU / 36 + p
        x1, y1 = cx + np.cos(a1) * R, cy + np.sin(a1) * R
        x2, y2 = cx + np.cos(a1) * (R + (7 if i % 3 == 0 else 3)), cy + np.sin(a1) * (R + (7 if i % 3 == 0 else 3))
        d.line([(x1, y1), (x2, y2)], fill=rgb(c1, 0.34 if i % 3 else 0.66), width=2)
    # 进度弧（循环扫描）
    sweep = (0.5 + 0.5 * np.sin(p - 1.0)) * 280
    d.arc((cx - R - 10, cy - R - 10, cx + R + 10, cy + R + 10),
          -90, -90 + sweep, fill=rgb(c2, 0.65), width=2)
    # 四角科技角标
    m, s = 22, 14
    for X, Y, dx, dy in [(m, m, 1, 1), (W - m, m, -1, 1), (m, H - m, 1, -1), (W - m, H - m, -1, -1)]:
        d.line([(X, Y), (X + dx * s, Y)], fill=rgb(c1, 0.40), width=2)
        d.line([(X, Y), (X, Y + dy * s)], fill=rgb(c1, 0.40), width=2)
    # 底部进度条 + 数字刻度
    y = H - 128
    d.line([(W * 0.22, y), (W * 0.78, y)], fill=rgb(c1, 0.26), width=2)
    prog = (0.5 + 0.5 * np.cos(p)) if loop else intro
    d.line([(W * 0.22, y), (W * (0.22 + 0.56 * prog), y)], fill=rgb(c2, 0.85), width=2)
    for i in range(9):
        x = W * (0.22 + 0.56 * i / 8)
        d.line([(x, y - 3), (x, y + 3)], fill=rgb(c1, 0.34), width=2)
    # 实时读数：进度百分比 + 相位帧号（纯 ASCII，循环段严格 2π 周期）
    pct = int(round(prog * 100))
    d.text((W * 0.22, y + 10), 'LOAD  %03d%%' % pct, font=FONT_SM, fill=rgb(c1, 0.55))
    d.text((W * 0.78 - d.textlength('SYS  READY', font=FONT_SM), y + 10),
           'SYS  READY', font=FONT_SM, fill=rgb(c2, 0.45))
    # 底部透视网格地平线：收敛线 + 逐渐变密的水平线（科技纵深）
    hy = H - 96
    for k in range(-4, 5):
        d.line([(W / 2 + k * 12, hy), (W / 2 + k * 58, H)], fill=rgb(c1, 0.12), width=1)
    for j in range(1, 6):
        q = j / 5.0
        yy = hy + q * q * (H - hy)
        d.line([(W / 2 - (0.06 + 0.44 * q) * W, yy), (W / 2 + (0.06 + 0.44 * q) * W, yy)],
               fill=rgb(c2, 0.10 + 0.06 * q), width=1)
    return L


def label(theme, alpha, ph=0.0):
    T = TH[theme]
    L = Image.new('RGB', (W, 160), (0, 0, 0))
    d = ImageDraw.Draw(L)
    a = max(0.10, alpha)
    p = ph * TAU
    txt = T['label']
    widths = [d.textlength(ch, font=FONT) for ch in txt]
    x = (W - (sum(widths) + 5 * (len(txt) - 1))) / 2
    # 逐字符错峰亮度波：整数倍周期，循环首尾逐像素一致
    for ci, (ch, cw) in enumerate(zip(txt, widths)):
        wave = 0.72 + 0.28 * (0.5 + 0.5 * np.sin(p + ci * 0.55))
        if ch != ' ':
            d.text((x, 18), ch, font=FONT, fill=rgb(T['txt'], a * wave))
        x += cw + 5
    sub = T['sub']
    sw = d.textlength(sub, font=FONT_SM)
    d.text(((W - sw) / 2, 66), sub, font=FONT_SM, fill=rgb(T['txt'], a * 0.60))
    d.line([(W * 0.30, 98), (W * 0.70, 98)], fill=rgb(T['txt'], a * 0.50), width=2)
    return L


def screen(a, b):
    return 255.0 - (255.0 - a) * (255.0 - b) / 255.0


def frame(theme, idx, total, loop):
    if loop:
        ph, intro = idx / total, 1.0
    else:
        ph, intro = idx / max(1, total - 1), ease(idx / max(1, total - 1) * 1.8)
    a = np.asarray(base(theme, ph, intro), dtype=np.float32)
    a = screen(a, np.asarray(glow_layer(theme, ph, intro), dtype=np.float32))
    a = screen(a, np.asarray(hud_layer(theme, ph, intro, loop), dtype=np.float32))
    # 进场光爆：开场的极短全屏渐亮，之后归零（不进入循环段）
    if not loop and idx < 8:
        flash = (1.0 - idx / 8.0) ** 2 * 42.0
        a += flash * np.array([0.85, 0.95, 1.0], dtype=np.float32)[None, None, :]
    lb = np.asarray(label(theme, intro, ph), dtype=np.float32)
    y0 = H - 170
    a[y0:y0 + 160, :, :] = screen(a[y0:y0 + 160, :, :], lb)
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
    for th in ('aurora', 'abyss', 'minimal', 'nebula'):
        build(th, os.path.join(outdir, 'bootanimation-%s.zip' % th))
