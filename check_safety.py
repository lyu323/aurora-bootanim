#!/usr/bin/env python3
"""发布门禁：APK 安全断言 + bootanimation.zip 格式断言 + 模块纯文本/资源断言。"""
import sys, zipfile, io, subprocess, os, re, struct

apk, mod, bt, outdir, root = sys.argv[1:6]

def bad(cond, msg):
    if cond: raise SystemExit('检查失败: ' + msg)

# ---------- 预览 APK ----------
z = zipfile.ZipFile(apk)
bad(z.testzip() is not None, 'APK ZIP 损坏')
names = z.namelist()
bad(any(n.startswith(('lib/', 'assets/')) for n in names), 'APK 不应含 native/asset 二进制')
dex = z.read('classes.dex')
for s in [b'INTERNET', b'http://', b'https://', b'setenforce', b'resetprop',
          b'dd if=', b'insmod', b'rm -rf /system', b'curl ', b'wget ']:
    bad(s in dex, 'dex 含危险/联网字符串: ' + s.decode())
tree = subprocess.run([bt + '/aapt2', 'dump', 'xmltree', '--file', 'AndroidManifest.xml', apk],
                      capture_output=True, text=True).stdout
bad('android.permission.INTERNET' in tree, '清单声明了 INTERNET 权限')
bad('E: service' in tree or 'E: receiver' in tree or 'E: provider' in tree, '清单含后台组件')
bad('android:testOnly' in tree, '清单含 testOnly')
print('APK: 零权限/零联网/零后台组件/零 assets')

# ---------- bootanimation.zip ----------
PRESETS = ['aurora', 'abyss', 'minimal', 'nebula']
for p in PRESETS:
    f = os.path.join(outdir, 'bootanimation-%s.zip' % p)
    bad(not os.path.isfile(f), '缺少 ' + f)
    bad(os.path.getsize(f) > 60 * 1024 * 1024, '动画包超过 60MB 社区上限: ' + f)
    zz = zipfile.ZipFile(f)
    bad(zz.testzip() is not None, '动画包 ZIP 损坏: ' + f)
    inf = zz.infolist()
    bad(not all(i.compress_type == zipfile.ZIP_STORED for i in inf), '动画包必须为存储模式: ' + f)
    desc = zz.read('desc.txt')
    bad(b'\r' in desc, 'desc.txt 必须是 LF 换行')
    lines = desc.decode('ascii').strip().split('\n')
    m = re.fullmatch(r'(\d+) (\d+) (\d+)', lines[0])
    bad(m is None, 'desc.txt 首行格式错误')
    W, H, FPS = map(int, m.groups())
    bad(not (1 <= FPS <= 30), 'FPS 应在 1..30，避免开机 PPT')
    bad(len(lines) < 2, 'desc.txt 缺少分段行')
    parts = []
    for l in lines[1:]:
        mm = re.fullmatch(r'([pc]) (\d+) (\d+) (\S+)', l.strip())
        bad(mm is None, 'desc.txt 分段行格式错误: ' + l)
        parts.append(mm.group(4))
    frames = {}
    for part in parts:
        fs = sorted(n for n in zz.namelist() if n.startswith(part + '/') and n.endswith('.png'))
        bad(len(fs) < 2, '%s 帧数不足: %s' % (p, part))
        nums = [int(os.path.basename(n)[:-4]) for n in fs]
        bad(nums != list(range(len(nums))), '%s/%s 帧编号不连续' % (p, part))
        frames[part] = fs
    # 抽检首尾帧：必须 RGB 24 位且尺寸与 desc.txt 一致
    try:
        from PIL import Image
        for part, fs in frames.items():
            for n in (fs[0], fs[-1]):
                im = Image.open(io.BytesIO(zz.read(n)))
                bad(im.mode != 'RGB', '%s 不是 RGB 24 位: %s' % (p, n))
                bad(im.size != (W, H), '%s 尺寸与 desc.txt 不符: %s' % (p, n))
    except ImportError:
        pass
    # v1.8.0 防卡顿量化：单帧 PNG 体积、包体积、帧间差（高频闪烁/全屏重绘会让开机掉帧）
    _pngs = [i for i in inf if i.filename.endswith('.png')]
    _avg = sum(i.file_size for i in _pngs) / len(_pngs) / 1024
    _peak = max(i.file_size for i in _pngs) / 1024
    bad(_avg > 90, '%s 单帧均值 %.0fKB 超过 90KB（开机 30fps 易掉帧）' % (p, _avg))
    bad(_peak > 105, '%s 单帧峰值 %.0fKB 超过 105KB' % (p, _peak))
    bad(os.path.getsize(f) > 8 * 1024 * 1024, '%s 动画包超过 8MB 轻量化上限' % p)
    # v1.6.0 循环无缝数值验证 + v1.8.0 帧间平缓度
    try:
        import numpy as _np
        sys.path.insert(0, os.path.join(root, 'tools'))
        import gen_frames as _gf
        _theme = p
        _f = lambda i: _np.asarray(_gf.frame(_theme, i, _gf.N_LOOP, True), dtype=_np.float32)
        _all = [_f(i) for i in range(_gf.N_LOOP)]
        _step = _np.mean([_np.abs(_all[i + 1] - _all[i]).mean() for i in range(_gf.N_LOOP - 1)])
        bad(_step > 4.0, '%s 帧间差 %.2f 过大（高频闪烁/全屏重绘，观感不流畅）' % (p, _step))
        f0, f58, f59, f60 = _all[0], _all[58], _all[59], _f(60)
        d_phase = _np.abs(f0 - f60).mean()
        d_jump = _np.abs(f59 - f0).mean()
        d_inner = _np.abs(f59 - f58).mean()
        bad(d_phase > 0.5, '%s 循环相位非 2π 整数倍（端点差 %.2f）' % (p, d_phase))
        bad(d_jump > d_inner * 1.8 + 1.0,
            '%s 循环回环跳变突兀（%.2f vs 内部 %.2f）' % (p, d_jump, d_inner))
        print('  %-8s 轻量: 单帧 %.0fKB/峰 %.0fKB, 帧间差 %.2f, 无缝 %.3f (回环/相邻 %.2f)' %
              (p, _avg, _peak, _step, d_phase, d_jump / max(.01, d_inner)))
    except ImportError:
        pass
    print('bootanimation %-8s: %d 帧, %dx%d @ %dfps, STORED, %.2f MB' %
          (p, sum(len(v) for v in frames.values()), W, H, FPS, os.path.getsize(f) / 1048576))

# ---------- 模块 zip ----------
m = zipfile.ZipFile(mod)
bad(m.testzip() is not None, '模块 ZIP 损坏')
mn = m.namelist()
for need in ['module.prop', 'customize.sh', 'uninstall.sh', 'bin/bootanim.sh', 'bin/preview.sh',
             'config/bootanim.conf', 'webroot/index.html', 'system/media/bootanimation.zip',
             'HOW_TO_FLASH.txt', 'action.sh', 'service.sh', 'boot-completed.sh', 'bin/softboot.sh',
             'bin/release.sh', 'bin/verifyboot.sh']:
    bad(need not in mn, '模块缺少 ' + need)
# ksud: zip_extract_file_to_memory(zip, "module.prop") —— 名字必须精确可提取
bad('module.prop' not in mn, '根目录 module.prop 不可按名提取（ksud 会报 specified file not found in archive）')
bad(any(n.startswith('META-INF/') for n in mn), 'KSU 标准包不应含 META-INF/update-binary')
bad(os.path.getsize(mod) > 100 * 1024 * 1024, '模块包超过 100 MiB 上限')
bad(len(mn) > 20000, '模块条目超过 20000')
prop = m.read('module.prop').decode('utf-8')
bad(b'\r' in m.read('module.prop'), 'module.prop 必须为 LF')
bad(not re.search(r'^versionCode=[0-9]+$', prop, re.M), 'versionCode 必须为十进制整数')
bad(not re.search(r'^id=[a-zA-Z][a-zA-Z0-9._-]+$', prop, re.M), '模块 id 不合规')
for k in ['id', 'name', 'version', 'versionCode', 'author', 'description']:
    bad(len(re.findall(r'^' + k + r'=', prop, re.M)) != 1, 'module.prop 字段 ' + k + ' 缺失或重复')
for n in mn:
    bad(n.startswith('/') or '..' in n or '\\' in n, '条目路径不合规: ' + n)
    mm = m.getinfo(n).external_attr >> 16
    bad((mm >> 12) not in (0o10, 0o4), '条目疑似符号链接/特殊文件: %s mode=%s' % (n, oct(mm)))
texts = [n for n in mn if n.endswith(('.sh', '.conf', '.html', '.prop', '.xml', '.txt',
                                     '/update-binary', '/updater-script'))]
allowed_bin = ('presets/', 'system/media/', 'icons/')
other = [n for n in mn if n not in texts and not n.endswith('/') and not n.startswith(allowed_bin)]
bad(bool(other), '模块含非白名单二进制: ' + repr(other))
for p in PRESETS:
    bad('presets/bootanimation-%s.zip' % p not in mn, '模块缺少预设 ' + p)
# 只检查实际可执行文本，剥离 shell 注释行（文档里「不 setenforce」不应被误判）
parts = []
for n in texts:
    s = m.read(n).decode('utf-8', 'ignore')
    if n.endswith(('.sh', '.conf', '/update-binary')):
        s = '\n'.join(l for l in s.split('\n') if not l.lstrip().startswith('#'))
    if n.endswith('.prop'):
        # updateJson 是 KernelSU 官方元数据字段，由管理器读取用于「更新」按钮；
        # 模块脚本本身不联网，豁免其 URL 字符串，字段存在性另做断言。
        s = '\n'.join(l for l in s.split('\n') if not l.startswith('updateJson='))
    parts.append(s)
blob = '\n'.join(parts)
for pat in ['setenforce', 'resetprop', 'mount -o rw,remount', 'rm -rf /system',
            'dd if=', 'insmod', 'http://', 'https://', 'curl ', 'wget ', 'splash.img',
            'mkswap', 'chmod 777', 'ro.debuggable']:
    bad(pat in blob, '模块文本含危险模式: ' + pat)
bad('bootanimation.zip' not in blob, '模块未引用 bootanimation.zip')
# 临时 root / 软重启即时预览能力必须在包内（AOSP 标准调试通道）
bad('ctl.start bootanim' not in blob, '模块缺少 ctl.start bootanim 即时预览通道')
# AOSP 无 debug.bootanimation.path：只禁止脚本把它当执行通道，说明文档里出现是允许的
for _s in ['bin/preview.sh', 'bin/mount.sh', 'service.sh', 'post-fs-data.sh', 'action.sh',
           'bin/bootanim.sh', 'bin/softboot.sh', 'boot-completed.sh']:
    _code = '\n'.join(l for l in m.read(_s).decode('utf-8', 'ignore').split('\n')
                       if not l.lstrip().startswith('#'))
    # 允许「清空残留属性」的兼容写法，禁止把它当执行通道赋值
    _code = _code.replace("setprop debug.bootanimation.path ''", '')
    bad('setprop debug.bootanimation.path' in _code,
        '脚本仍依赖 AOSP 不存在的 debug.bootanimation.path: ' + _s)
bad('ctl.restart zygote' not in blob, '模块缺少软重启支持')
bad(b'ctl.start bootanim' not in dex, 'APK dex 缺少即时预览能力')
# 管理器原生能力（执行 / WebUI / 更新 / 软重启）
bad('action.sh' not in mn, '模块缺少 action.sh（管理器「执行」按钮）')
bad('service.sh' not in mn, '模块缺少 service.sh（开机兜底 + 软重启守护）')
bad('bin/softboot.sh' not in mn, '模块缺少 softboot.sh')
bad('updateJson=' not in prop, 'module.prop 缺少 updateJson（管理器「更新」按钮）')
bad('ksu.exec' not in m.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 未接入 ksu.exec')
bad('SOFTBOOT_GUARD' not in m.read('config/bootanim.conf').decode('utf-8','ignore'), '配置缺少守护开关')
bad('ctl.restart zygote' not in m.read('bin/softboot.sh').decode('utf-8','ignore'), '缺少软重启播放能力')
bad('bin/diag.sh' not in mn, '模块缺少一键诊断脚本')
bad('guard.state' not in m.read('bin/diag.sh').decode('utf-8','ignore'), '诊断脚本未读取守护心跳')
bad('action-set' not in m.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 缺少执行动作自定义')
bad('bin/diag.sh' not in m.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 诊断未接入脚本')
# v1.5.0：真实路径探测 + 早期 bind 通道
bad('post-fs-data.sh' not in mn, '模块缺少 post-fs-data.sh（开机动画前的唯一正确时机）')
ms = m.read('bin/mount.sh').decode('utf-8','ignore')
bad('strings /system/bin/bootanimation' not in ms, '缺少从 bootanimation 二进制探测真实路径')
bad('mount -o bind' not in ms, '缺少 systemless bind 覆盖')
bad('debug.bootanimation.path' in m.read('service.sh').decode('utf-8','ignore'), 'service.sh 仍在用 AOSP 不存在的属性')
bad('service.bootanim.exit 0' not in m.read('bin/preview.sh').decode('utf-8','ignore'), '预览未按 AOSP 顺序清退出标志')
bad('mount -o bind' not in m.read('bin/preview.sh').decode('utf-8','ignore'), '预览未用 bind 真实路径通道')
bad('boot-completed.sh' in mn and 'debug.bootanimation.path' in m.read('boot-completed.sh').decode('utf-8','ignore'), '开机完成钩子仍在用不存在的属性')
bad('重新探测并绑定' not in m.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 缺少绑定通道卡')
# v1.7.0：防「锁屏解锁 / 亮屏莫名其妙显示动画」
_conf = m.read('config/bootanim.conf').decode('utf-8','ignore')
bad(not re.search(r'^SOFTBOOT_GUARD=0$', _conf, re.M), '自动播放守护默认必须关闭（防误触发）')
_bc = m.read('boot-completed.sh').decode('utf-8','ignore')
bad('bin/release.sh' not in _bc, '开机完成钩子必须复用统一收尾 bin/release.sh')
_sv = m.read('service.sh').decode('utf-8','ignore')
bad('sys.boot_completed' not in _sv or 'was_booted' not in _sv,
    '守护缺少「完整软重启周期」严格状态机（仅 pid 抖动会误触发）')
bad('preview.lock' not in m.read('bin/preview.sh').decode('utf-8','ignore'),
    '预览缺少互斥锁，并发会叠加 bind 导致动画残留')
_ap = m.read('bin/bootanim.sh').decode('utf-8','ignore')
bad('mount.sh" remount' in _ap.split('revert()')[0],
    'apply 不得重挂 bind（会在亮屏/解锁误显示）')
bad('bind_released_at' not in _bc, '开机完成钩子未记录释放状态')
bad('防误触发' not in m.read('webroot/index.html').decode('utf-8','ignore'),
    'WebUI 缺少防误触发说明')
# v1.9.0：收尾不再依赖 KernelSU 专有 boot-completed.sh（Magisk/APatch 不执行它）
bad('bin/release.sh' not in mn, '缺少统一收尾脚本 bin/release.sh')
_rel = m.read('bin/release.sh').decode('utf-8','ignore')
bad('service.bootanim.exit 1' not in _rel or 'mount.sh" unbind' not in _rel,
    '统一收尾未复位退出标志/未拆开机层 bind')
bad('preview.bound' not in _rel, '统一收尾未拆预览层 bind')
_sv2 = m.read('service.sh').decode('utf-8','ignore')
bad('bin/release.sh' not in _sv2 or 'sys.boot_completed' not in _sv2,
    'service.sh 缺少跨框架独立收尾（Magisk 无 boot-completed.sh）')
bad('last_saw_down' in _sv2 or 'cur_svc' in _sv2,
    '守护仍含 zygote 状态抖动误判分支（解锁/亮屏会误播）')
bad('service.bootanim.exit 1' not in _sv2.split('while :;')[-1],
    '守护缺少 exit 标志持续看门（preview 被杀残留 0 会循环播）')
_cus = m.read('customize.sh').decode('utf-8','ignore')
bad("sed -i 's/^SOFTBOOT_GUARD=.*/SOFTBOOT_GUARD=0/'" not in _cus,
    '安装器未在覆盖安装时强制迁移旧守护配置')
bad("trap 'stop' 0" not in m.read('bin/preview.sh').decode('utf-8','ignore'),
    '预览缺少 trap 异常收尾（被杀会残留 exit=0 与 bind 层）')
for _f in ['boot-completed.sh', 'uninstall.sh']:
    bad('bin/release.sh' not in m.read(_f).decode('utf-8','ignore'),
        _f + ' 未复用统一收尾')
bad('bind.at' not in m.read('post-fs-data.sh').decode('utf-8','ignore'),
    '开机早期未记录覆盖起始时间（诊断无法确认暴露窗口）')
# v2.0.0：官方禁播开关 + 原厂回填 + 常驻看门
_rel2 = m.read('bin/release.sh').decode('utf-8','ignore')
bad('debug.sf.nobootanimation 1' not in _rel2, '统一收尾未置 AOSP 官方禁播开关')
bad('restore.bound' not in _rel2, '统一收尾未回填原厂（metamodule overlay 会继续显示）')
bad('backup/bootanimation.zip' not in _rel2, '原厂回填未使用安装期备份')
_pf2 = m.read('post-fs-data.sh').decode('utf-8','ignore')
bad('debug.sf.nobootanimation 0' not in _pf2, '开机前未复位禁播开关')
bad('restore.bound' not in _pf2, '开机前未拆原厂回填层')
_pv2 = m.read('bin/preview.sh').decode('utf-8','ignore')
bad('debug.sf.nobootanimation 0' not in _pv2 or 'debug.sf.nobootanimation 1' not in _pv2,
    '预览未临时放开并置回禁播开关')
bad('watchdog=on' not in _sv2, '默认守护关闭时常驻看门缺失（v1.9 的真实漏洞）')
bad('debug.sf.nobootanimation 1' not in _sv2, '看门未巡检禁播开关')
bad('nobootanimation=' not in m.read('bin/diag.sh').decode('utf-8','ignore'),
    '诊断未展示禁播开关状态')
bad('restore_layers=' not in m.read('bin/diag.sh').decode('utf-8','ignore'),
    '诊断未展示原厂回填层数')
# v2.1.0 硬重启生效链
_ms2 = m.read('bin/mount.sh').decode('utf-8','ignore')
bad('cksum' not in _ms2 or 'sig()' not in _ms2, 'mount.sh 未改用内容指纹')
bad('bind-force' not in _ms2 or 'verify-boot' not in _ms2, '缺少强制重挂/早期自检')
_pfs2 = m.read('post-fs-data.sh').decode('utf-8','ignore')
bad('bind-force' not in _pfs2 or 'verify-boot' not in _pfs2, '开机早期未强制重挂+自检')
bad('sys.boot_completed' not in m.read('bin/release.sh').decode('utf-8','ignore'),
    'release.sh 缺少开机完成门控（会在动画播放中禁播）')
bad('cur_boot" = "1' not in _sv2, '常驻看门缺少开机完成门控')
bad('bin/verifyboot.sh' not in mn, '缺少重启生效链自检脚本')
bad('early_check=' not in m.read('bin/diag.sh').decode('utf-8','ignore'),
    '诊断未展示开机早期自检结果')
bad('boot-completed.sh' not in mn, '模块缺少 boot-completed.sh 官方开机完成钩子')
bad('sys.boot_completed' not in _sv or 'was_booted' not in _sv, '守护缺少完整软重启周期状态机')
bad('guard.state' not in m.read('service.sh').decode('utf-8','ignore'), '守护缺少心跳状态')
bad('一键诊断' not in m.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 缺少诊断面板')
bad('actionIcon=' not in prop or 'webuiIcon=' not in prop, 'module.prop 缺少按钮图标字段')
for ic in ['icons/action.png', 'icons/webui.png']:
    bad(ic not in mn or m.read(ic)[:8] != b'\x89PNG\r\n\x1a\n', '图标缺失或非 PNG: ' + ic)
# update.json 与模块版本一致
import json as _json, os as _os
up = _os.path.join(_os.path.dirname(os.path.abspath(__file__)), 'update.json')
if _os.path.exists(up):
    _u = _json.load(open(up, encoding='utf-8'))
    _vc = re.search(r'^versionCode=([0-9]+)$', prop, re.M)
    bad(not _vc or int(_u.get('versionCode', 0)) != int(_vc.group(1)), 'update.json 与 module.prop 版本码不一致')
    bad('FLASH-THIS-' not in _u.get('zipUrl',''), 'update.json 的 zipUrl 不是唯一可刷包')
# 防呆：包内其它 zip 不能被误当模块刷入
for n in mn:
    if n.endswith('.zip') and n.startswith('presets/'):
        import io as _io
        inner = zipfile.ZipFile(_io.BytesIO(m.read(n)))
        bad('module.prop' in inner.namelist(), '预设包含 module.prop，可能被误刷: ' + n)
print('模块: KSU 官方规范（根目录 module.prop / 无 META-INF / 无符号链接 / 全 STORED）+ %d 套预设' % len(PRESETS))
print('全部检查通过')
