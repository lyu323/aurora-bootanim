#!/usr/bin/env python3
"""按 KernelSU 官方规范精确打包模块 ZIP（修复 specified file not found in archive）。

ksud 的 `_install_module` 第一步是
`zip_extract_file_to_memory(zip, PathBuf::from("module.prop"), ...)`，
按**精确名字**从 central directory 取根目录 `module.prop`；找不到就会打印
`- Error: specified file not found in archive`。因此本打包器保证：

- 条目名干净：根目录 `module.prop`，无 `./` 前缀、无顶层文件夹、无 `..`、无反斜杠
- 不含 `META-INF/`（KSU 官方模块包不需要；KSU 不支持 Recovery 安装）
- 一次性用 zipfile 写完整包，不二次追加、不使用符号链接
- 全部 ZIP_STORED，权限规范（脚本 0755 / 普通文件 0644 / 目录 0755）
- `system/media/bootanimation.zip` 预置默认预设，不再留空目录

另出一个 Magisk 兼容包：在主包基础上只追加两个纯文本 META-INF 条目。
"""
import io
import os
import re
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODULE = os.path.join(ROOT, 'module')
PRESETS = ['aurora', 'abyss', 'minimal', 'nebula']

# 源目录内需要打进包的文本/配置文件（相对路径）
SOURCES = [
    'module.prop',
    'customize.sh',
    'uninstall.sh',
    'action.sh',
    'service.sh',
    'post-fs-data.sh',
    'boot-completed.sh',
    'bin/bootanim.sh',
    'bin/preview.sh',
    'bin/softboot.sh',
    'bin/diag.sh',
    'bin/mount.sh',
    'bin/release.sh',
    'bin/verifyboot.sh',
    'config/bootanim.conf',
    'webroot/index.html',
    'HOW_TO_FLASH.txt',
    'icons/action.png',
    'icons/webui.png',
]

MAGISK_UPDATE_BINARY = '''#!/sbin/sh
# Magisk 兼容入口（纯 shell 文本，无任何二进制/联网/提权逻辑）。
# Magisk App 刷入 zip 时会执行本文件并提供 ZIPFILE / OUTFD / TMPDIR。
# 这里只把模块文件解到模块目录并 source customize.sh，不做系统分区写入。
MODID=aurora_bootanim
MODPATH=/data/adb/modules_update/$MODID
mkdir -p "$MODPATH" 2>/dev/null
unzip -o "$ZIPFILE" -x 'META-INF/*' -d "$MODPATH" >/dev/null 2>&1
if [ -f "$MODPATH/customize.sh" ]; then
  . "$MODPATH/customize.sh"
fi
exit 0
'''


def mode_for(path, is_dir=False):
    if is_dir:
        return 0o40755
    return 0o100755 if path.endswith(('.sh', '/update-binary')) else 0o100644


def collect(outdir):
    """返回 [(条目名, 字节, 是否目录)]，顺序稳定。"""
    items = []

    # 目录条目（显式写入，权限规范，避免 zip 工具自动生成的异常 external_attr）
    for d in ['bin/', 'config/', 'icons/', 'presets/', 'system/', 'system/media/', 'webroot/']:
        items.append((d, b'', True))

    for rel in SOURCES:
        with open(os.path.join(MODULE, rel), 'rb') as f:
            items.append((rel, f.read(), False))

    # 三套预设作为普通文件条目写入（不复制、不硬链接、不符号链接）
    for p in PRESETS:
        with open(os.path.join(outdir, 'bootanimation-%s.zip' % p), 'rb') as f:
            items.append(('presets/bootanimation-%s.zip' % p, f.read(), False))

    # 安装即生效：预置默认预设到 systemless 覆盖路径
    with open(os.path.join(outdir, 'bootanimation-aurora.zip'), 'rb') as f:
        items.append(('system/media/bootanimation.zip', f.read(), False))
    return items


def write_zip(path, items, magisk=False):
    if os.path.exists(path):
        os.remove(path)
    with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_STORED, allowZip64=False) as z:
        for name, data, is_dir in items:
            zi = zipfile.ZipInfo(name)
            zi.compress_type = zipfile.ZIP_STORED
            zi.external_attr = mode_for(name, is_dir) << 16
            zi.create_system = 3  # Unix，保证 ksud 正确读取 unix_mode
            z.writestr(zi, data)
        if magisk:
            zi = zipfile.ZipInfo('META-INF/com/google/android/update-binary')
            zi.compress_type = zipfile.ZIP_STORED
            zi.external_attr = 0o100755 << 16
            zi.create_system = 3
            z.writestr(zi, MAGISK_UPDATE_BINARY.encode('utf-8'))
            zi2 = zipfile.ZipInfo('META-INF/com/google/android/updater-script')
            zi2.compress_type = zipfile.ZIP_STORED
            zi2.external_attr = 0o100644 << 16
            zi2.create_system = 3
            z.writestr(zi2, b'#MAGISK\n')
    print('%-56s %d bytes, %d entries' % (os.path.basename(path), os.path.getsize(path),
                                          len(zipfile.ZipFile(path).infolist())))


def selfcheck(path, magisk=False):
    """模拟 ksud / KernelSU Modules 的安装前预检。"""
    z = zipfile.ZipFile(path)
    assert z.testzip() is None, 'ZIP 损坏'
    names = z.namelist()
    size = os.path.getsize(path)
    assert size <= 100 * 1024 * 1024, '模块包超过 100 MiB'
    assert len(names) <= 20000, '条目超过 20000'
    # ksud: zip_extract_file_to_memory(zip, "module.prop")
    assert 'module.prop' in names, '根目录缺少 module.prop（ksud 会报 specified file not found in archive）'
    prop = z.read('module.prop').decode('utf-8')
    keys = {}
    for line in prop.splitlines():
        if '=' in line:
            k, v = line.split('=', 1)
            assert k not in keys, 'module.prop 键重复: ' + k
            keys[k.strip()] = v.strip()
    for k in ['id', 'name', 'version', 'versionCode', 'author', 'description']:
        assert k in keys, 'module.prop 缺字段 ' + k
    assert re.fullmatch(r'[a-zA-Z][a-zA-Z0-9._-]+', keys['id']), '模块 id 不合规'
    assert keys['versionCode'].isdigit() and 1 <= int(keys['versionCode']) <= 2147483647, 'versionCode 不合规'
    assert b'\r' not in prop.encode(), 'module.prop 必须是 LF'

    for i in z.infolist():
        n = i.filename
        assert not n.startswith('/') and '..' not in n and '\\' not in n, '条目路径不合规: ' + n
        assert i.compress_type == zipfile.ZIP_STORED, '条目不是存储模式: ' + n
        m = i.external_attr >> 16
        assert (m >> 12) in (0o10, 0o4), '条目不是普通文件/目录（疑似符号链接）: %s mode=%s' % (n, oct(m))
        if i.file_size:
            assert i.file_size / max(1, i.compress_size) <= 200, '压缩比超限: ' + n
    if not magisk:
        assert not any(n.startswith('META-INF/') for n in names), 'KSU 主包不应含 META-INF'
    else:
        assert 'META-INF/com/google/android/update-binary' in names, 'Magisk 包缺少 update-binary'
    assert 'system/media/bootanimation.zip' in names, '缺少安装即生效的 systemless 覆盖文件'
    assert 'customize.sh' in names and 'bin/preview.sh' in names
    assert 'HOW_TO_FLASH.txt' in names, '缺少防呆说明文件'
    # 图二/图三式管理器能力：执行按钮 / WebUI / 更新检查 / 软重启守护
    for need in ['action.sh', 'service.sh', 'bin/softboot.sh', 'webroot/index.html']:
        assert need in names, '缺少模块能力文件: ' + need
    assert 'bin/diag.sh' in names, '缺少一键诊断脚本'
    for need in ['post-fs-data.sh', 'bin/mount.sh']:
        assert need in names, '缺少早期 bind 通道文件: ' + need
    ms = z.read('bin/mount.sh').decode('utf-8','ignore')
    assert 'mount -o bind' in ms and 'strings /system/bin/bootanimation' in ms, 'mount.sh 未实现真实路径探测+bind'
    assert 'debug.bootanimation.path' not in z.read('service.sh').decode('utf-8','ignore'), 'service.sh 仍依赖不存在的调试属性'
    assert 'service.bootanim.exit 0' in z.read('bin/preview.sh').decode('utf-8','ignore'), '预览未清退出标志'
    assert 'action-now' in z.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 缺少执行动作自定义'
    assert 'updateJson=' in prop, 'module.prop 缺少 updateJson 更新检查入口'
    assert 'ksu.exec' in z.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 未接入 ksu.exec'
    assert 'ctl.restart zygote' in z.read('bin/softboot.sh').decode('utf-8','ignore'), '缺少软重启播放能力'
    assert 'SOFTBOOT_GUARD' in z.read('config/bootanim.conf').decode('utf-8','ignore'), '缺少守护开关'
    assert 'boot-completed.sh' in names, '缺少开机完成钩子'
    sv = z.read('service.sh').decode('utf-8','ignore')
    assert 'sys.boot_completed' in sv and 'was_booted' in sv, '守护缺少完整软重启周期状态机'
    assert 'guard.state' in sv, '守护缺少心跳状态'
    conf = z.read('config/bootanim.conf').decode('utf-8','ignore')
    assert re.search(r'^SOFTBOOT_GUARD=0$', conf, re.M), '自动播放默认必须关闭'
    bc = z.read('boot-completed.sh').decode('utf-8','ignore')
    assert 'bin/release.sh' in bc, '开机完成钩子未复用统一收尾 bin/release.sh'
    assert 'preview.lock' in z.read('bin/preview.sh').decode('utf-8','ignore'), '预览缺少互斥锁'
    _bs = z.read('bin/bootanim.sh').decode('utf-8','ignore')
    _apply = _bs.split('revert()')[0]
    assert 'mount.sh" remount' not in _apply, 'apply 不应重挂 bind（防亮屏/解锁误显示）'
    assert 'bin/release.sh' in names, '缺少统一收尾脚本 bin/release.sh'
    _sv = z.read('service.sh').decode('utf-8','ignore')
    assert 'bin/release.sh' in _sv and 'sys.boot_completed' in _sv, 'service.sh 缺少独立收尾（Magisk 无 boot-completed.sh）'
    assert 'last_saw_down' not in _sv and 'cur_svc' not in _sv, '守护仍有 zygote 抖动误判分支'
    assert 'SOFTBOOT_GUARD=0' in z.read('customize.sh').decode('utf-8','ignore'), '安装器未强制迁移旧守护配置'
    assert "trap 'stop' 0" in z.read('bin/preview.sh').decode('utf-8','ignore'), '预览缺少 trap 异常收尾'
    assert 'bin/release.sh' in z.read('boot-completed.sh').decode('utf-8','ignore'), 'boot-completed 未复用统一收尾'
    assert 'bin/release.sh' in z.read('uninstall.sh').decode('utf-8','ignore'), '卸载未复用统一收尾'
    # v2.0.0 只在开机播一次：官方开关 + 原厂回填 + 常驻看门
    _rel = z.read('bin/release.sh').decode('utf-8','ignore')
    assert 'debug.sf.nobootanimation 1' in _rel, '统一收尾未置官方禁播开关'
    assert 'restore.bound' in _rel, '统一收尾未做原厂回填（metamodule overlay 仍会显示）'
    _pf = z.read('post-fs-data.sh').decode('utf-8','ignore')
    assert 'debug.sf.nobootanimation 0' in _pf, '开机前未复位禁播开关（下次开机动画会消失）'
    assert 'restore.bound' in _pf, '开机前未拆原厂回填层'
    _pv = z.read('bin/preview.sh').decode('utf-8','ignore')
    assert 'debug.sf.nobootanimation 0' in _pv and 'debug.sf.nobootanimation 1' in _pv, '预览未临时放开并置回禁播开关'
    assert 'watchdog=on' in z.read('service.sh').decode('utf-8','ignore'), '默认守护关闭时常驻看门缺失'
    # v2.1.0 硬重启生效链
    _ms = z.read('bin/mount.sh').decode('utf-8','ignore')
    assert 'sig()' in _ms and 'cksum' in _ms, 'mount.sh 未改用内容指纹'
    assert 'bind-force' in _ms and 'verify-boot' in _ms, '缺少强制重挂/早期自检子命令'
    assert 'stat -c %s "$f" 2>/dev/null)" = "$(stat -c %s "$ZIP"' not in _ms, '仍靠大小相同跳过（会误判）'
    _pfs = z.read('post-fs-data.sh').decode('utf-8','ignore')
    assert 'bind-force' in _pfs and 'verify-boot' in _pfs, '开机早期未强制重挂+自检'
    assert 'bin/verifyboot.sh' in names, '缺少重启生效链自检脚本'
    assert 'sys.boot_completed' in z.read('bin/release.sh').decode('utf-8','ignore'), 'release 缺少开机完成门控'
    assert 'cur_boot" = "1' in z.read('service.sh').decode('utf-8','ignore'), '看门缺少开机完成门控'
    assert '一键诊断' in z.read('webroot/index.html').decode('utf-8','ignore'), 'WebUI 缺少诊断面板'
    for ic in ['icons/action.png', 'icons/webui.png']:
        assert ic in names and z.read(ic)[:8] == b'\x89PNG\r\n\x1a\n', '图标缺失或非 PNG: ' + ic
    assert 'actionIcon=' in prop and 'webuiIcon=' in prop, 'module.prop 缺少按钮图标字段'
    # 防呆：包内其它 zip 绝不能含有 module.prop，避免用户解压后误刷
    for n in names:
        if n.endswith('.zip') and n.startswith('presets/'):
            inner = zipfile.ZipFile(io.BytesIO(z.read(n)))
            assert 'module.prop' not in inner.namelist(), '预设包不应含 module.prop'
    print('  预检通过: module.prop 可按名提取 / 路径合规 / 无符号链接 / 全 STORED')


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'out')
    ver = sys.argv[2] if len(sys.argv) > 2 else 'v1.1.1'
    items = collect(outdir)
    ksu = os.path.join(outdir, 'AuroraBootAnim-%s-module.zip' % ver)
    mgk = os.path.join(outdir, 'AuroraBootAnim-%s-module-magisk.zip' % ver)
    write_zip(ksu, items, False)
    selfcheck(ksu, False)
    write_zip(mgk, items, True)
    selfcheck(mgk, True)
