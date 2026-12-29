# 极光开机动画 AuroraBootAnim v1.0.0

新建独立仓库首发：**3 套自制开机动画 + 可回滚模块 + 纯本地预览 APK**。
原创代码、逐帧程序生成，无外部素材、无联网、无恶意代码。

## 三套动画

| 预设 | 画面 | 体积 |
|---|---|---|
| aurora | 极光晶核：双色极光丝带 / 菱形晶核 / 星点 | 6.5 MB |
| abyss | 深渊心跳：暗红血月 / 灰烬雨 / 裂隙 | 5.5 MB |
| minimal | 极简环：双色渐次点亮圆环 | 3.6 MB |

统一 540×1200 / 24fps、60 帧（part0 进场 36 + part1 无缝循环 24）、
RGB 24 位 PNG、ZIP_STORED 存储模式、desc.txt LF、帧名连续。

## 模块

`systemless` 覆盖 `system/media/bootanimation.zip`；安装期备份原动画，
`bin/bootanim.sh` 支持 `apply / status / verify / list / revert`；
WebUI 给命令与故障恢复说明；卸载只清自身配置，系统分区从未改写。

## 预览 APK

纯 Canvas 实时重绘三套动画、切换预览、复制切换命令；零权限、零联网、零 assets、无后台组件，
固定证书 `117a6c81…7d40`，后续版本可直接覆盖。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；`check_safety.py` 门禁通过：
动画包 STORED / desc.txt / 帧连续 / RGB 24 位 / 尺寸 / ≤60MB 逐套校验，
模块纯文本脚本且无危险模式，APK 零权限零后台组件；v3 签名有效。
`SHA256SUMS.txt` 覆盖 5 个交付物。

边界：只换第二屏动画，第一屏 splash 不动；KSU 3.x 需 metamodule，
部分厂商 ROM 有系统校验；OTA 前先卸载模块；卡开机进安全模式或 `touch .../disable` 后重启。
**未做真机刷入、挂载与开机播放验证**，也不会改变开机速度或系统性能。
