#!/usr/bin/env python3
"""生成模块自带的两个按钮图标（actionIcon / webuiIcon）。

纯 PIL 绘制，无外部素材、无联网。KernelSU 官方 module.prop 支持可选的
actionIcon / webuiIcon 字段（模块目录内的相对路径），管理器在「执行」「打开」按钮旁显示。
输出 96×96 RGBA PNG，圆角玻璃底 + 渐变描边 + 极简符号。
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

S = 96


def glow_base(accent):
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # 圆角玻璃底
    d.rounded_rectangle((4, 4, S - 5, S - 5), radius=26,
                        fill=(10, 24, 36, 225), outline=(*accent, 190), width=2)
    # 中心柔光
    g = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(g)
    gd.ellipse((18, 18, S - 18, S - 18), fill=(*accent, 70))
    g = g.filter(ImageFilter.GaussianBlur(14))
    im.alpha_composite(g)
    return im


def save(path, im):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path, format='PNG', optimize=False)
    print('icon ->', path, os.path.getsize(path), 'bytes')


def action_icon(path):
    a = (127, 240, 198)
    im = glow_base(a)
    d = ImageDraw.Draw(im)
    # 循环箭头 + 播放三角：表达「轮换并预览」
    d.arc((24, 24, 72, 72), 40, 320, fill=(*a, 235), width=5)
    d.polygon([(69, 22), (75, 14), (60, 18)], fill=(*a, 235))
    d.polygon([(40, 36), (40, 60), (61, 48)], fill=(235, 255, 245, 245))
    d.line((24, 78, 72, 78), fill=(*a, 90), width=2)
    save(path, im)


def webui_icon(path):
    a = (175, 150, 255)
    im = glow_base(a)
    d = ImageDraw.Draw(im)
    cx, cy = S / 2, S / 2
    for r, br in [(28, 110), (18, 200), (9, 245)]:
        d.polygon([(cx, cy - r), (cx + r * 0.62, cy), (cx, cy + r), (cx - r * 0.62, cy)],
                  outline=(*a, br), width=2)
    d.ellipse((cx - 3, cy - 3, cx + 3, cy + 3), fill=(235, 255, 245, 245))
    d.line((22, cy, 34, cy), fill=(*a, 120), width=2)
    d.line((62, cy, 74, cy), fill=(*a, 120), width=2)
    save(path, im)


if __name__ == '__main__':
    root = sys.argv[1] if len(sys.argv) > 1 else 'module/icons'
    action_icon(os.path.join(root, 'action.png'))
    webui_icon(os.path.join(root, 'webui.png'))
