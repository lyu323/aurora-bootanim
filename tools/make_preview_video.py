#!/usr/bin/env python3
"""生成极光开机动画预览视频（MP4 / H.264 / 30fps）。

不引入任何外部素材、不联网：直接从三套 bootanimation.zip 里读 PNG 帧，
加纯代码绘制的片头/章节卡与交叉淡化转场，交给 ffmpeg 编码。
"""
import io
import os
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image, ImageDraw, ImageFont

FPS = 30
VW, VH = 360, 800
FONT_B = ImageFont.load_default(size=30)
FONT_S = ImageFont.load_default(size=16)
THEMES = [('aurora', 'A U R O R A', '极光晶核 · 双色丝带 / 旋转晶核 / 粒子轨道'),
          ('abyss', 'K S U Y U', '深渊心跳 · 血月 / 灰烬雨 / 脉冲环'),
          ('minimal', 'AURORA BOOT', '极简环 · 渐次点亮 / 粒子轨道 / 扫描线')]


def center(d, y, txt, font, fill):
    w = d.textlength(txt, font=font)
    d.text(((VW - w) / 2, y), txt, font=font, fill=fill)


def title_card(main, sub, accent):
    im = Image.new('RGB', (VW, VH), (5, 10, 16))
    d = ImageDraw.Draw(im)
    # 极简装饰：中心菱形 + 横线
    cx, cy = VW / 2, VH * 0.44
    d.polygon([(cx, cy - 34), (cx + 20, cy), (cx, cy + 34), (cx - 20, cy)], outline=accent, width=2)
    d.line([(VW * 0.2, VH * 0.58), (VW * 0.8, VH * 0.58)], fill=accent, width=1)
    center(d, VH * 0.64, main, FONT_B, (230, 245, 250))
    center(d, VH * 0.70, sub, FONT_S, accent)
    center(d, VH * 0.92, 'BOOT ANIMATION  /  30 FPS  /  96 FRAMES', FONT_S, (120, 160, 175))
    return im


def fade(a, b, n=8):
    """交叉淡化转场帧序列。"""
    out = []
    for i in range(n):
        out.append(Image.blend(a, b, (i + 1) / (n + 1.0)))
    return out


def read_frames(z, part):
    names = sorted(n for n in z.namelist() if n.startswith(part + '/') and n.endswith('.png'))
    return [Image.open(io.BytesIO(z.read(n))).convert('RGB').resize((VW, VH), Image.BILINEAR)
            for n in names]


def build(outdir, outmp4):
    seq = []
    # 片头
    head = title_card('AURORA  BOOTANIM', '极光开机动画 v1.1.1 · 三套预设预览', (127, 240, 198))
    seq += [head] * 18
    last = head

    for key, main, sub in THEMES:
        z = zipfile.ZipFile(os.path.join(outdir, 'bootanimation-%s.zip' % key))
        acc = {'aurora': (127, 240, 198), 'abyss': (220, 90, 115), 'minimal': (120, 220, 200)}[key]
        card = title_card(main, sub, acc)
        seq += fade(last, card, 8)
        seq += [card] * 14
        fs = read_frames(z, 'part0') + read_frames(z, 'part1')
        seq += fs
        last = fs[-1]

    tail = title_card('AURORA  BOOTANIM', '临时 root / 软重启即时预览 · 完整开机自动播放', (127, 240, 198))
    seq += fade(last, tail, 8)
    seq += [tail] * 20

    work = tempfile.mkdtemp(prefix='auroravid.', dir=os.environ.get('TMPDIR', '/tmp'))
    try:
        for i, im in enumerate(seq):
            im.save(os.path.join(work, '%05d.png' % i), format='PNG', compress_level=1)
        cmd = ['ffmpeg', '-y', '-loglevel', 'error',
               '-framerate', str(FPS), '-i', os.path.join(work, '%05d.png'),
               '-c:v', 'libx264', '-preset', 'medium', '-crf', '20',
               '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
               '-an', outmp4]
        subprocess.run(cmd, check=True)
        print('video ->', outmp4, os.path.getsize(outmp4), 'bytes,', len(seq), 'frames,',
              '%.1fs' % (len(seq) / FPS), '@', VW, 'x', VH, FPS, 'fps')
    finally:
        import shutil
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else 'out'
    ver = sys.argv[2] if len(sys.argv) > 2 else 'v1.1.1'
    build(outdir, os.path.join(outdir, 'AuroraBootAnim-%s-preview.mp4' % ver))
