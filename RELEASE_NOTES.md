# 极光开机动画 AuroraBootAnim v1.1.1

**修复刷写失败 `Error: specified file not found in archive`，并优化动画图片；
同时保留 v1.1.0 的炫酷 30fps/96 帧、预览视频、临时 root 与软重启即时预览。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装。

## ① 刷写失败根因与修复（重点）

ksud 的 `_install_module` 第一步是
`zip_extract_file_to_memory(zip, "module.prop")`，按**精确名字**从根目录取
`module.prop`，取不到就打印 `- Error: specified file not found in archive`。
上一版包里有三处不规范：

| 问题 | 修复 |
|---|---|
| 自带 `META-INF/com/google/android/update-binary`，与 KSU 内嵌 installer 冲突；脚本里 `'system/*'` 通配匹配不到任何条目 | **KSU 主包完全移除 META-INF**，按官方规范只留根目录 `module.prop` + 可选 `customize.sh` |
| 两次 `zip` 追加 + 符号链接打包 presets，条目权限异常（`0o100777` / 目录 `0o40777`） | 改用 `tools/pack_module.py` 一次性 `zipfile` 精确写入，权限统一 0644/0755，无符号链接、无二次追加 |
| `system/` 是空目录，安装期才生成覆盖文件 | 预置 `system/media/bootanimation.zip`，安装即生效；`customize.sh` 仍可按配置改成其它预设 |

门禁新增**模拟 ksud 预检**：`module.prop` 可按名提取、路径无 `..`/绝对路径/反斜杠、
无符号链接、全 STORED、≤100MiB、≤20000 条目、id/versionCode 合规。
另出 `AuroraBootAnim-v1.1.1-module-magisk.zip`（主包 + 两个纯文本 META-INF 条目）供 Magisk 系管理器。

## ② 动画图片优化

- 帧分辨率 540×1200 → **360×800**，与 1080×2400 同为 9:20 等比，bootanimation 居中显示不拉伸
- 单套 21.2/14.6/14.4MB → **15.0/11.2/10.3MB**，开机读取更快，呼应社区"包体积影响卡第一屏时间"
- 透视网格与斜向能量带亮度调低、丝带高频抖动收敛，修掉画面发灰/横条纹感；中心辉光与晶核更突出
- 仍为 RGB 24 位 PNG、ZIP_STORED、desc.txt LF、帧名连续、30fps / 96 帧

## ③ 视觉与流畅度（承自 v1.1.0）

| 项 | 初版 | v1.1.1 |
|---|---|---|
| 帧率 / 帧数 | 24fps / 60 帧 | **30fps / 96 帧** |
| 进场 | 线性淡入 | easeOutCubic 缓动 |
| 循环 | 周期函数 | 2π 整数倍周期，首尾**严格无缝** |
| 特效 | 丝带/晶核/星点 | 多层高斯辉光、4 条多频丝带、粒子椭圆轨道、旋转晶核、脉动光环、透视网格地平线、逐字符字距淡入、扫描线 / 心跳波形 |

三套：`aurora` 极光晶核 15.0MB、`abyss` 深渊心跳 11.2MB、`minimal` 极简环 10.3MB。
仍是 RGB 24 位 PNG、ZIP_STORED、desc.txt LF、帧名连续、FPS 不超社区上限。

## ④ 预览视频

`AuroraBootAnim-v1.1.1-preview.mp4`：H.264 / yuv420p / 360×800 / 30fps / 13.3s / 400 帧，
片头 + 三套章节卡 + 交叉淡化转场 + 片尾，无声（无外部素材）。由
`tools/make_preview_video.py` 从三套 zip 直接读帧生成，可复现。

## ⑤ 临时 root / 软重启也可用

软重启不重走开机流程，正常开机动画不会出现。v1.1.1 用 AOSP 标准调试通道
`debug.bootanimation.path` + `ctl.start bootanim` + `service.bootanim.exit` 手动拉起，
**只需一次性临时 root**，不刷模块、不改系统分区、不硬重启、不依赖 metamodule 挂载。

- 独立脚本 `aurora-preview.sh`（Release 单发）：`sh aurora-preview.sh <zip> 5`，
  支持 `--softreboot` / `--stop` / `--status`
- 模块 `bin/preview.sh`：直接用自带三套预设，`--softreboot` 播放后执行 `ctl.restart zygote`
- 预览 APK 新卡片：「播放当前预设 / 停止动画 / 软重启并播放 / 查看状态」，
  点击后一次 `su -c` 调用（常量命令），回显 root 身份与调试属性
- `bootanim.sh preview <preset|zip> [secs]` 统一入口，WebUI 补完整命令与说明

这一通道也顺带解决「KSU 3.x 需 metamodule / 厂商系统校验覆盖不到 `/system/media`」时看不到动画的问题。

## ⑥ 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；`check_safety.py` 门禁通过：
逐套校验 STORED / desc.txt / 帧连续 / RGB 24 位 / 尺寸 / ≤60MB；
模块纯文本脚本剥离注释后无危险模式、且含即时预览三要素与软重启支持；
APK 零权限零联网零后台组件且 dex 含即时预览能力；v3 签名有效。
`SHA256SUMS.txt` 覆盖 8 个交付物（含 Magisk 兼容包）。

边界：只换第二屏动画，第一屏 splash 不动；KSU 3.x 需 metamodule 才挂 `system/`，
部分厂商 ROM 有系统校验；OTA 前先卸载模块；卡开机进安全模式或 `touch .../disable` 后重启。
`ctl.restart zygote` 会重载正在使用的 App，属用户主动触发的预期行为。
**未做真机刷入、挂载、软重启与开机播放验证**。
