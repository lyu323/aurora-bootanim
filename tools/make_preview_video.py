#!/usr/bin/env python3
"""生成极光开机动画预览视频（MP4 / H.264 / 30fps）。

不引入任何外部素材、不联网：直接从四套 bootanimation.zip 里读 PNG 帧，
加纯代码绘制的片头/章节卡与交叉淡化转场，交给 ffmpeg 编码。
章节卡只用 ASCII（PIL 内嵌字体无中文字形，避免豆腐块）。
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
THEMES = [('aurora', 'A U R O R A', 'AURORA CORE  /  HELIX FLOW  /  HEX CORE', (127, 240, 198)),
          ('abyss', 'K S U Y U', 'ABYSS PULSE  /  HEARTBEAT  /  RIFT', (255, 100, 125)),
          ('minimal', 'AURORA BOOT', 'NOVA GENESIS  /  RAY BURST  /  ORBIT', (150, 225, 240)),
          ('nebula', 'N E B U L A', 'NEBULA VORTEX  /  SPIRAL ARMS  /  CLUSTERS', (215, 160, 245))]


def center(d, y, txt, font, fill):
    w = d.textlength(txt, font=font)
    d.text(((VW - w) / 2, y), txt, font=font, fill=fill)


def title_card(main, sub, accent):
    im = Image.new('RGB', (VW, VH), (5, 10, 16))
    d = ImageDraw.Draw(im)
    # 渐变底 + 中心柔光
    px = im.load()
    for y in range(VH):
        u = y / VH
        r = int(6 + 10 * (1 - u) + 16 * max(0, 1 - abs(u - 0.44) * 4))
        g = int(12 + 14 * (1 - u) + 20 * max(0, 1 - abs(u - 0.44) * 4))
        b = int(20 + 18 * (1 - u) + 26 * max(0, 1 - abs(u - 0.44) * 4))
        for x in range(VW):
            px[x, y] = (r, g, b)
    cx, cy = VW / 2, VH * 0.44
    # 三层同心菱形 + 环
    for k, (s, br) in enumerate([(46, 0.20), (32, 0.45), (20, 0.95)]):
        d.polygon([(cx, cy - s), (cx + s * 0.6, cy), (cx, cy + s), (cx - s * 0.6, cy)],
                  outline=tuple(int(c * br) for c in accent))
    d.arc((cx - 78, cy - 78, cx + 78, cy + 78), -90, 210, fill=tuple(int(c * 0.35) for c in accent), width=1)
    d.line([(VW * 0.18, VH * 0.60), (VW * 0.82, VH * 0.60)], fill=tuple(int(c * 0.6) for c in accent), width=1)
    center(d, VH * 0.645, main, FONT_B, (235, 248, 252))
    center(d, VH * 0.705, sub, FONT_S, accent)
    center(d, VH * 0.92, 'BOOT ANIMATION  /  30 FPS  /  96 FRAMES', FONT_S, (120, 160, 175))
    return im


def fade(a, b, n=8):
    return [Image.blend(a, b, (i + 1) / (n + 1.0)) for i in range(n)]


def read_frames(z, part):
    names = sorted(n for n in z.namelist() if n.startswith(part + '/') and n.endswith('.png'))
    return [Image.open(io.BytesIO(z.read(n))).convert('RGB').resize((VW, VH), Image.BILINEAR)
            for n in names]


def build(outdir, outmp4, ver):
    seq = []
    head = title_card('AURORA  BOOTANIM', 'FOUR PRESETS  /  %s SHOWCASE' % ver, (127, 240, 198))
    seq += [head] * 18
    last = head

    for key, main, sub, acc in THEMES:
        z = zipfile.ZipFile(os.path.join(outdir, 'bootanimation-%s.zip' % key))
        card = title_card(main, sub, acc)
        seq += fade(last, card, 8)
        seq += [card] * 14
        fs = read_frames(z, 'part0') + read_frames(z, 'part1')
        seq += fs
        last = fs[-1]

    tail = title_card('AURORA  BOOTANIM', 'TEMP ROOT / SOFT REBOOT READY  /  NO SPLASH', (127, 240, 198))
    seq += fade(last, tail, 8)
    seq += [tail] * 20

    work = tempfile.mkdtemp(prefix='auroravid.', dir=os.environ.get('TMPDIR', '/tmp'))
    try:
        for i, im in enumerate(seq):
            im.save(os.path.join(work, '%05d.png' % i), format='PNG', compress_level=1)
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error',
                        '-framerate', str(FPS), '-i', os.path.join(work, '%05d.png'),
                        '-c:v', 'libx264', '-preset', 'medium', '-crf', '20',
                        '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
                        '-an', outmp4], check=True)
        print('video ->', outmp4, os.path.getsize(outmp4), 'bytes,', len(seq), 'frames,',
              '%.1fs' % (len(seq) / FPS), '@', VW, 'x', VH, FPS, 'fps')
    finally:
        import shutil
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else 'out'
    ver = sys.argv[2] if len(sys.argv) > 2 else 'v1.2.0'
    build(outdir, os.path.join(outdir, 'AuroraBootAnim-%s-preview.mp4' % ver), ver)
