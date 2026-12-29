# 极光开机动画 AuroraBootAnim v1.1.0

**更炫酷、更流畅，发预览视频，并支持临时 root 与软重启即时使用。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖 v1.0.0。

## ① 视觉与流畅度升级

| 项 | v1.0.0 | v1.1.0 |
|---|---|---|
| 帧率 / 帧数 | 24fps / 60 帧 | **30fps / 96 帧** |
| 进场 | 线性淡入 | easeOutCubic 缓动 |
| 循环 | 周期函数 | 2π 整数倍周期，首尾**严格无缝** |
| 特效 | 丝带/晶核/星点 | 多层高斯辉光、4 条多频丝带、粒子椭圆轨道、旋转晶核、脉动光环、透视网格地平线、逐字符字距淡入、扫描线 / 心跳波形 |

三套：`aurora` 极光晶核 21.2MB、`abyss` 深渊心跳 14.6MB、`minimal` 极简环 14.4MB。
仍是 RGB 24 位 PNG、ZIP_STORED、desc.txt LF、帧名连续、FPS 不超社区上限。

## ② 预览视频

`AuroraBootAnim-v1.1.0-preview.mp4`：H.264 / yuv420p / 360×800 / 30fps / 13.3s / 400 帧，
片头 + 三套章节卡 + 交叉淡化转场 + 片尾，无声（无外部素材）。由
`tools/make_preview_video.py` 从三套 zip 直接读帧生成，可复现。

## ③ 临时 root / 软重启也可用（重点）

软重启不重走开机流程，正常开机动画不会出现。v1.1.0 用 AOSP 标准调试通道
`debug.bootanimation.path` + `ctl.start bootanim` + `service.bootanim.exit` 手动拉起，
**只需一次性临时 root**，不刷模块、不改系统分区、不硬重启、不依赖 metamodule 挂载。

- 独立脚本 `aurora-preview.sh`（Release 单发）：`sh aurora-preview.sh <zip> 5`，
  支持 `--softreboot` / `--stop` / `--status`
- 模块 `bin/preview.sh`：直接用自带三套预设，`--softreboot` 播放后执行 `ctl.restart zygote`
- 预览 APK 新卡片：「播放当前预设 / 停止动画 / 软重启并播放 / 查看状态」，
  点击后一次 `su -c` 调用（常量命令），回显 root 身份与调试属性
- `bootanim.sh preview <preset|zip> [secs]` 统一入口，WebUI 补完整命令与说明

这一通道也顺带解决「KSU 3.x 需 metamodule / 厂商系统校验覆盖不到 `/system/media`」时看不到动画的问题。

## ④ 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；`check_safety.py` 门禁通过：
逐套校验 STORED / desc.txt / 帧连续 / RGB 24 位 / 尺寸 / ≤60MB；
模块纯文本脚本剥离注释后无危险模式、且含即时预览三要素与软重启支持；
APK 零权限零联网零后台组件且 dex 含即时预览能力；v3 签名有效。
`SHA256SUMS.txt` 覆盖 7 个交付物。

边界：只换第二屏动画，第一屏 splash 不动；KSU 3.x 需 metamodule 才挂 `system/`，
部分厂商 ROM 有系统校验；OTA 前先卸载模块；卡开机进安全模式或 `touch .../disable` 后重启。
`ctl.restart zygote` 会重载正在使用的 App，属用户主动触发的预期行为。
**未做真机刷入、挂载、软重启与开机播放验证**。
