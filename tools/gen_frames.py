#!/usr/bin/env python3
"""极光开机动画帧生成器 v2.0.0（轻量化 + 电影感：更流畅、更炫酷精致、不掉帧）。

纯代码确定性绘制，无外部素材、无联网、无随机源（相位只依赖帧序号），
帧内容完全一致；PNG 编码字节依赖 Pillow 版本，发布以 CI 的 SHA256SUMS 为准。

规格：360x800 / 30fps / 96 帧（part0 进场 36 + part1 无缝循环 60）
- 所有相位均为 2π 整数倍周期函数 ⇒ part1 首尾严格连续，零跳帧
- 进场 easeOutCubic + 徽标描边逐段画出 + 中心光爆收敛 + 文字淡入
- 分层渲染：numpy 低频渐变底 → 低分辨率柔光层（放大+模糊）
  → 全分辨率几何徽标/HUD 细线层（清晰） → 标题层

v1.8.0 卡顿根因与修复（可量化）：
  v1.7.0 每帧 ~140-165KB、4 套合计 ~55MB，且每帧几乎全屏都在变，
  开机时与 zygote / system_server / 包扫描争抢 IO 和 GPU 纹理上传带宽，
  30fps（33ms/帧）下容易掉帧。同时 64 颗星尘、52 粒子拖尾、逐字符波、
  HUD 数字等高频细节让画面显杂乱，不够精致。
  本版「少即是多」：
    - 去掉全部高频碎元素，改用大面积低频柔光 + 干净对称几何徽标
    - 底色色阶量化（每通道 43 级），PNG 滤波更有效，单帧体积降 60%+
    - 运动改为缓慢低频（1 圈/循环、呼吸幅度 0.1），帧间差更小，观感更顺
    - PNG 用 optimize + compress_level=9 编码，进一步减小读取量
  门禁新增单帧均值/峰值、包体积与帧间差上限，防止以后改动画又悄悄变卡。
  v1.9.0 精致化（全部低频，仍严守轻量护栏）：中心辉光提亮、暗角收浅、
  几何母题加双层柔光与更粗描边、四角角标随进场依次亮起、标题下沿微光带、
  主题色相缓慢呼吸；运动仍 1 圈/循环、呼吸幅度 0.10，帧间差不变量级。
  v2.0.0 电影感：大面积主题色「扫光带」缓慢上下巡游、上下边缘光晕、
  徽标外圈 12 刻度环、进度条端点光点、眉标题排版、进场光爆染主题色；
  全部低频大面积，仍整数倍相位，单帧体积与帧间差保持同量级。

四套共用同一套电影级管线，配色与几何母题不同：
  aurora  极光核心：青蓝紫 / 六边晶核 / 极光绸带
  abyss   深渊脉冲：暗红金 / 双环破碎弧 / 柔和心跳
  minimal 新星诞生：冷白金 / 同心圆与射线 / 水平扫描光
  nebula  星云涡旋：紫粉青 / 三条螺旋臂 / 涡旋吸积环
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


def quant(a, step=6):
    """低频色阶量化：暗色渐变观感不变，但 PNG 滤波后连续字节大增，体积骤降。"""
    return (np.round(a / step) * step).clip(0, 255)


def ease(x):
    x = max(0.0, min(1.0, x))
    return 1.0 - (1.0 - x) ** 3


def rgb(t, k=1.0):
    return tuple(int(max(0, min(255, c * k))) for c in t)


def base(theme, ph, intro):
    """numpy 渐变底 + 大范围柔光呼吸 + 暗角（全低频，无色噪点）。"""
    T = TH[theme]
    yy = np.linspace(0.0, 1.0, H, dtype=np.float32)[:, None]
    xx = np.linspace(0.0, 1.0, W, dtype=np.float32)[None, :]
    p = ph * TAU
    wob = 0.5 + 0.5 * np.sin(p)          # 整数倍周期，首尾一致
    top = np.array(T['top'], dtype=np.float32) * (0.94 + 0.12 * wob)
    bot = np.array(T['bot'], dtype=np.float32)
    a = np.zeros((H, W, 3), dtype=np.float32)
    for k in range(3):
        a[:, :, k] = top[k] * (1 - yy) + bot[k] * yy

    cx, cy = 0.5, 0.44
    d2 = (xx - cx) ** 2 + (yy - cy) ** 2
    # 三层大半径柔光，呼吸幅度小（0.90~1.0），运动更缓、帧间差更小
    # 主题色相缓慢呼吸：三色柔光权重随相位低频交替，仍是整数倍周期（首尾一致）
    w1 = 0.34 + 0.06 * np.sin(p)
    w2 = 0.33 + 0.06 * np.sin(p + TAU / 3)
    w3 = 0.33 + 0.06 * np.sin(p + 2 * TAU / 3)
    for rad, amp, tint, w in [(0.20, 82, T['c1'], w1), (0.075, 94, T['c2'], w2),
                              (0.022, 84, T['hot'], w3)]:
        g = np.exp(-d2 / rad) * amp * w * 3.0 * (0.90 + 0.10 * np.sin(p))
        a += g[:, :, None] * np.array(tint, dtype=np.float32)[None, None, :] / 255.0
    a *= (0.55 + 0.45 * intro)
    # v2.0.0 主题色扫光带：一条大面积极缓正弦带，1 圈/循环巡游（整数倍相位）
    band_y = 0.30 + 0.40 * (0.5 + 0.5 * np.sin(p))
    band = np.exp(-((yy - band_y) ** 2) / 0.022)
    sweep = band * (16 + 6 * np.sin(p * 2))
    a += sweep[:, :, None] * (np.array(T['c2'], dtype=np.float32)[None, None, :] / 255.0)
    # 上下边缘光晕，压住纯黑边界、让画面有"画框"感
    edge = (np.exp(-(yy ** 2) / 0.006) + np.exp(-((1 - yy) ** 2) / 0.006)) * 9
    a += edge[:, :, None] * (np.array(T['c1'], dtype=np.float32)[None, None, :] / 255.0)
    v = 1.0 - 0.26 * ((xx - 0.5) ** 2 + (yy - 0.5) ** 2) * 2.2
    a *= v[:, :, None]
    return clamp8(quant(a))


def glow_layer(theme, ph, intro):
    """低分辨率画大面积柔光，放大+模糊 → 电影级辉光，且高频极少。"""
    T = TH[theme]
    w, h = W // 2, H // 2
    L = Image.new('RGB', (w, h), (0, 0, 0))
    d = ImageDraw.Draw(L)
    p = ph * TAU
    cx, cy = w / 2.0, h * 0.44
    c1, c2, c3, hot = T['c1'], T['c2'], T['c3'], T['hot']

    # 共通：中心光爆（进场收敛）/ 循环段柔和脉冲
    burst = (1.0 - intro) if intro < 1 else 0.10 * (0.5 + 0.5 * np.sin(p * 2))
    if burst > 0.01:
        r = (22 + 110 * (1 - intro)) if intro < 1 else (30 + 5 * np.sin(p * 2))
        for i in range(4, 0, -1):
            # 内层热白、外层染主题色，光爆不再是一团白
            col = hot if i <= 2 else c2
            d.ellipse((cx - r * i / 4, cy - r * i / 4, cx + r * i / 4, cy + r * i / 4),
                      fill=rgb(col, 0.10 * burst * (5 - i)))
    # v2.0.0 外圈大光环：低频、缓慢呼吸，给徽标一圈"场"
    halo = 84 + 6 * np.sin(p * 2)
    d.ellipse((cx - halo, cy - halo, cx + halo, cy + halo),
              outline=rgb(c1, 0.10 + 0.04 * (0.5 + 0.5 * np.sin(p))), width=6)

    # 共通：两道缓慢扩张的柔光冲击环（整数倍周期，首尾无缝）
    for k in range(2):
        q = (ph * 2 + k / 2.0) % 1.0
        rr = 30 + q * (w * 0.55)
        alpha = (1 - q) ** 1.8
        d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360,
              fill=rgb([c1, c2][k], 0.26 * alpha), width=4)

    # 共通：8 颗大颗粒轨道光点（替代 v1.7 的 52 粒子 + 64 星尘）
    for i in range(8):
        a0 = i * TAU / 8
        rad = (0.20 + 0.10 * (0.5 + 0.5 * np.sin(p + i))) * w
        ang = a0 + p
        px, py = cx + np.cos(ang) * rad, cy + np.sin(ang) * rad * 0.80
        col = [c1, c2, c3, hot][i % 4]
        d.ellipse((px - 3.0, py - 3.0, px + 3.0, py + 3.0), fill=rgb(col, 0.85))
        d.ellipse((px - 7, py - 7, px + 7, py + 7), outline=rgb(col, 0.26), width=2)

    if theme == 'aurora':
        # 宽幅极光绸带：4 条低频弯曲色带，大面积铺陈
        for k, col in enumerate([c1, c3, c2, c1]):
            pts = []
            for x in range(0, w + 4, 4):
                u = x / w
                y = cy - 60 + k * 32 + np.sin(u * 5.2 + p + k * 1.3) * 20 \
                    + np.sin(u * 2.3 - p * 2 + k) * 10
                pts.append((x, y))
            d.line(pts, fill=rgb(col, 0.10 * (0.5 + 0.5 * intro)), width=30)
            d.line(pts, fill=rgb(col, 0.19 * (0.5 + 0.5 * intro)), width=12)
        # 六边晶核（慢旋）
        ang = p
        r = (26 + 3 * np.sin(p * 2)) * (0.55 + 0.45 * intro)
        for scale, col, wid in [(1.0, c2, 4), (0.62, hot, 3)]:
            poly = [(cx + np.cos(ang + j * TAU / 6) * r * scale,
                     cy + np.sin(ang + j * TAU / 6) * r * scale) for j in range(6)]
            d.polygon(poly, outline=rgb(col, 0.85), width=wid)

    elif theme == 'abyss':
        # 柔和心跳包络（高斯型，无硬边）
        beat = np.exp(3.2 * (np.cos(p * 2) - 1)) + 0.40 * np.exp(3.2 * (np.cos(p * 2 - 0.8) - 1))
        for k in range(2):
            rr = 34 + 20 * k + 7 * beat
            for s in range(4):
                a1 = p * (1 if k % 2 == 0 else -1) + s * TAU / 4
                d.arc((cx - rr, cy - rr, cx + rr, cy + rr),
                      int(np.degrees(a1)), int(np.degrees(a1 + 1.05)),
                      fill=rgb([c1, c2][k], 0.48 + 0.28 * beat), width=4)
        # 破碎弧外层柔光（低频加厚，不增高频细节）
        for k2 in range(2):
            rr2 = 34 + 20 * k2 + 7 * beat
            d.arc((cx - rr2 - 7, cy - rr2 - 7, cx + rr2 + 7, cy + rr2 + 7), 0, 360,
                  fill=rgb([c1, c2][k2], 0.10), width=9)
        r = (26 + 5 * beat) * (0.6 + 0.4 * intro)
        d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=rgb(c1, 0.88), width=4)
        d.ellipse((cx - r * 0.62, cy - r * 0.62, cx + r * 0.62, cy + r * 0.62),
                  outline=rgb(c2, 0.50), width=3)

    elif theme == 'nebula':
        # 三条对数螺旋臂（旋转 + 呼吸）
        for k, col in enumerate([c1, c2, c3]):
            pts = []
            for j in range(30):
                u = j / 29.0
                a1 = u * 4.0 + k * TAU / 3 + p * (1 if k % 2 == 0 else -1)
                r = (8 + u * 76) * (0.90 + 0.10 * np.sin(p * 2 + k))
                pts.append((cx + np.cos(a1) * r, cy + np.sin(a1) * r * 0.74))
            d.line(pts, fill=rgb(col, 0.10 * (0.5 + 0.5 * intro)), width=15)
            d.line(pts, fill=rgb(col, 0.74 * (0.5 + 0.5 * intro)), width=4)
        for k in range(2):
            rr = (38 + 16 * k) * (0.90 + 0.10 * np.sin(p - k * 0.7))
            a1 = np.degrees(p * (1 if k % 2 == 0 else -1) + k * 1.4)
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), a1, a1 + 240,
                  fill=rgb([c1, c3][k], 0.45), width=3)
        d.ellipse((cx - 7, cy - 7, cx + 7, cy + 7), fill=rgb(hot, 0.85))

    else:  # minimal / 新星
        for i in range(12):
            a1 = i * TAU / 12 + p * 0.0
            ln = (28 + 14 * (0.5 + 0.5 * np.sin(p * 2 + i * 0.5))) * (0.55 + 0.45 * intro)
            d.line([(cx + np.cos(a1) * 22, cy + np.sin(a1) * 22),
                    (cx + np.cos(a1) * (22 + ln), cy + np.sin(a1) * (22 + ln))],
                   fill=rgb([c1, c2, c3][i % 3], 0.42), width=4)
        for k in range(2):
            rr = 36 + 20 * k + 3 * np.sin(p - k)
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360,
                  fill=rgb([c1, c2][k], 0.12), width=11)
            d.arc((cx - rr, cy - rr, cx + rr, cy + rr), 0, 360,
                  fill=rgb([c1, c2][k], 0.54), width=3)
        d.ellipse((cx - 6, cy - 6, cx + 6, cy + 6), fill=rgb(hot, 0.92))

    # 高亮核心点（单个，不铺碎点）
    d.ellipse((cx - 5, cy - 5, cx + 5, cy + 5), fill=rgb(hot, 0.92))
    d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), outline=rgb(hot, 0.20), width=2)
    return L.resize((W, H), Image.BILINEAR).filter(ImageFilter.GaussianBlur(1.6))


def hud_layer(theme, ph, intro, loop):
    """全分辨率清晰层：进场逐段画出的徽标环 + 克制 HUD 细线。"""
    T = TH[theme]
    L = Image.new('RGB', (W, H), (0, 0, 0))
    d = ImageDraw.Draw(L)
    p = ph * TAU
    cx, cy = W / 2.0, H * 0.44
    c1, c2 = T['c1'], T['c2']

    R = 116
    # 进场：主环随 intro 从 -90° 逐段画出；循环段完整且缓慢旋转
    sweep = 300 * intro
    d.arc((cx - R, cy - R, cx + R, cy + R), -90, -90 + sweep, fill=rgb(c1, 0.46), width=3)
    # 24 刻度（比 v1.7 的 36 更少、更干净），随时间整体旋转一圈
    for i in range(24):
        a1 = -np.pi / 2 + i * TAU / 24 + p
        x1, y1 = cx + np.cos(a1) * R, cy + np.sin(a1) * R
        leng = 8 if i % 3 == 0 else 4
        x2, y2 = cx + np.cos(a1) * (R + leng), cy + np.sin(a1) * (R + leng)
        d.line([(x1, y1), (x2, y2)], fill=rgb(c1, 0.66 if i % 3 == 0 else 0.32), width=2)
    # v2.0.0 外圈 12 刻度环：比内圈更稀疏、更淡，形成双层机械感
    R2 = R + 28
    d.arc((cx - R2, cy - R2, cx + R2, cy + R2), -90, -90 + 300 * intro,
          fill=rgb(c2, 0.20), width=2)
    for i in range(12):
        a2 = -np.pi / 2 + i * TAU / 12 - p * 0.5
        x1, y1 = cx + np.cos(a2) * R2, cy + np.sin(a2) * R2
        x2, y2 = cx + np.cos(a2) * (R2 + 6), cy + np.sin(a2) * (R2 + 6)
        d.line([(x1, y1), (x2, y2)], fill=rgb(c2, 0.30), width=2)
    # 进度弧：循环扫描（整数倍周期）
    s = (0.5 + 0.5 * np.sin(p - 1.0)) * 260
    d.arc((cx - R - 12, cy - R - 12, cx + R + 12, cy + R + 12),
          -90, -90 + s, fill=rgb(c2, 0.64), width=3)
    # 四角角标：进场时按 intro 依次亮起（左上→右上→左下→右下），循环段全亮
    m, ss = 24, 14
    ci = 0
    for X, Y, dx, dy in [(m, m, 1, 1), (W - m, m, -1, 1), (m, H - m, 1, -1), (W - m, H - m, -1, -1)]:
        a_corner = min(1.0, max(0.0, intro * 4 - ci)) if not loop else 1.0
        if a_corner > 0.02:
            col = rgb(c1, 0.42 * a_corner)
            d.line([(X, Y), (X + dx * ss, Y)], fill=col, width=2)
            d.line([(X, Y), (X, Y + dy * ss)], fill=col, width=2)
        ci += 1
    # 底部进度条（进场单调升到 1，循环段 cos 从 1 起，接续不回缩）
    # v1.8.0 修历史 bug：旧 y=H-132 正好横穿标题文字（abyss 尤其明显，像删除线）；
    # 移到标题层分隔线下方，形成「标题→副标题→分隔线→进度条」的干净节奏。
    y = H - 42
    prog = (0.5 + 0.5 * np.cos(p)) if loop else intro
    d.line([(W * 0.24, y), (W * 0.76, y)], fill=rgb(c1, 0.24), width=2)
    d.line([(W * 0.24, y), (W * (0.24 + 0.52 * prog), y)], fill=rgb(c2, 0.85), width=3)
    # 端点光点（随进度走，整数倍相位，循环首尾一致）
    ex = W * (0.24 + 0.52 * prog)
    d.ellipse((ex - 3, y - 3, ex + 3, y + 3), fill=rgb(T['hot'], 0.85))
    for i in range(7):
        x = W * (0.24 + 0.52 * i / 6)
        d.line([(x, y - 4), (x, y + 4)], fill=rgb(c1, 0.34), width=2)
    return L


def label(theme, alpha):
    """标题层：字距展开的主标题 + 小号副标题 + 分隔线。"""
    T = TH[theme]
    L = Image.new('RGB', (W, 160), (0, 0, 0))
    d = ImageDraw.Draw(L)
    a = max(0.10, alpha)
    col = rgb(T['txt'], a)
    txt = T['label']
    widths = [d.textlength(ch, font=FONT) for ch in txt]
    x = (W - (sum(widths) + 5 * (len(txt) - 1))) / 2
    for ch, cw in zip(txt, widths):
        if ch != ' ':
            d.text((x, 18), ch, font=FONT, fill=col)
        x += cw + 5
    # v2.0.0 眉标题：主标题上方一行极淡小字，排版更精致（循环段恒定）
    brow = 'A U R O R A   B O O T   S Y S T E M'
    bw = d.textlength(brow, font=FONT_SM)
    d.text(((W - bw) / 2, 2), brow, font=FONT_SM, fill=rgb(T['txt'], a * 0.30))
    sub = T['sub']
    sw = d.textlength(sub, font=FONT_SM)
    d.text(((W - sw) / 2, 68), sub, font=FONT_SM, fill=rgb(T['txt'], a * 0.60))
    d.line([(W * 0.32, 100), (W * 0.68, 100)], fill=rgb(T['txt'], a * 0.48), width=2)
    d.line([(W * 0.36, 106), (W * 0.64, 106)], fill=rgb(T['hot'], a * 0.16), width=3)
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
    # 进场极短全屏渐亮，之后归零（不进入循环段）
    if not loop and idx < 8:
        flash = (1.0 - idx / 8.0) ** 2 * 36.0
        a += flash * np.array([0.85, 0.95, 1.0], dtype=np.float32)[None, None, :]
    lb = np.asarray(label(theme, intro), dtype=np.float32)
    y0 = H - 170
    a[y0:y0 + 160, :, :] = screen(a[y0:y0 + 160, :, :], lb)
    # 最终量化：抹掉屏幕混合产生的大量独立色阶，PNG 体积再降一截
    return Image.fromarray(clamp8(quant(a, 5)), 'RGB')


def build(theme, out):
    os.makedirs(os.path.dirname(out) or '.', exist_ok=True)
    desc = "%d %d %d\np 1 0 part0\np 0 0 part1\n" % (W, H, FPS)
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED) as z:
        z.writestr('desc.txt', desc.encode('ascii'))
        for part, n, loop in [('part0', N_IN, False), ('part1', N_LOOP, True)]:
            for i in range(n):
                buf = io.BytesIO()
                frame(theme, i, n, loop).save(buf, format='PNG', optimize=True, compress_level=9)
                z.writestr('%s/%05d.png' % (part, i), buf.getvalue())
    print('%-8s -> %s  %d bytes' % (theme, out, os.path.getsize(out)))


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else 'out'
    for th in ('aurora', 'abyss', 'minimal', 'nebula'):
        build(th, os.path.join(outdir, 'bootanimation-%s.zip' % th))
