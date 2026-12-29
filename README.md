# 极光开机动画 AuroraBootAnim

**3 套自制开机动画（bootanimation.zip）+ 一个可回滚的 KernelSU / Magisk / APatch 模块 + 一个纯本地预览 APK。**
全部帧由 `tools/gen_frames.py` 用 Python 确定性绘制，无外部素材、无联网、无恶意代码。

> 新建独立仓库，与 `lyu323/ksulyu`、`lyu323/aurora-tune` 等既有项目无代码或构建链关联。

## 交付物

| 文件 | 说明 |
|---|---|
| `bootanimation-aurora.zip` | 极光晶核：双色极光丝带 / 菱形晶核 / 星点 |
| `bootanimation-abyss.zip` | 深渊心跳：暗红血月 / 灰烬雨 / 裂隙 |
| `bootanimation-minimal.zip` | 极简环：双色渐次点亮圆环，体积最小 |
| `AuroraBootAnim-v1.0.0-module.zip` | 刷入模块，含 3 套预设、切换/还原脚本、WebUI |
| `AuroraBootAnim-v1.0.0-preview.apk` | 手机上预览三套动画（纯 Canvas 绘制，零权限零联网） |

## 动画规格

- `540 1200 24`，`p 1 0 part0` 进场 36 帧 + `p 0 0 part1` 无缝循环 24 帧，共 60 帧 / 套
- PNG 为 **RGB 24 位**、尺寸与 desc.txt 一致、帧名 `00000.png` 连续编号
- zip 全部 **ZIP_STORED（存储模式）**、desc.txt 为 LF、无压缩、无多余文件
- 单套 3.6~6.5MB，远低于社区建议的 60MB 上限；FPS 24 避免开机播成 PPT
- 画面低频、不过度复杂、不闪烁，控制在 2.5 秒一轮

## 使用

**模块**：管理器刷入 `AuroraBootAnim-v1.0.0-module.zip` → 重启。默认 `aurora`。
切换（重启生效）：

```sh
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply aurora
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply minimal
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh status   # 状态与备份
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh verify   # 校验三套包
sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh revert   # 还原安装前原动画
```

配置 `/data/adb/aurora_bootanim/bootanim.conf` 的 `PRESET=` 也可改。
原动画备份在 `/data/adb/aurora_bootanim/backup/`。

**单独用动画包**：把任一 `bootanimation-*.zip` 放进已有开机动画模块的
`system/media/bootanimation.zip` 位置即可。

**预览 APK**：装了就能看三套动画的实时 Canvas 预览，并可复制切换命令；不申请任何权限。

## 构建

```bash
python3 -m pip install pillow numpy
bash build.sh     # 需要 Android SDK build-tools 34 + platforms/android-34
```

`check_safety.py` 是发布门禁：APK 零权限/零联网/零后台组件；动画包校验 STORED、
desc.txt、帧连续、PNG RGB 24 位与尺寸、体积上限；模块仅纯文本脚本 + 预设资源且无危险模式。

## 边界与故障恢复

- **只替换第二屏开机动画**，第一屏厂商 logo / splash 分区不动；不刷 boot、不改系统分区。
- KernelSU 3.x 的 `system/` 挂载依赖 metamodule（社区实测推荐 Hybrid Mount）；
  `/system/media` 在部分机型是 `/product/media` 软链，覆盖不到就会「没效果」。
- vivo/OriginOS、新版 HyperOS/ColorOS 有系统校验，可能把替换还原或卡开机。
- **OTA 升级前先卸载本模块**；卡开机时进 Magisk/KSU 安全模式或
  `adb shell su -c 'touch /data/adb/modules/aurora_bootanim/disable'` 后重启卸载。
- 未在真机验证刷入、挂载与开机播放效果；模块 zip 与动画包的 SHA-256 只证明与本次 CI 构建一致。
