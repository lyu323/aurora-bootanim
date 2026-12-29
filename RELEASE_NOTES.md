# 极光开机动画 AuroraBootAnim v1.2.0

**修复刷写失败，动画全面重做得更炫酷，并把交付包做成不会刷错的形态。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装。

## ① 刷写失败根因与修复（重点）

`Error: specified file not found in archive` / `Error code: 1` 来自 ksud 的
`_install_module`：它第一步按**精确名字**从 ZIP 根目录取 `module.prop`，取不到就报错。
官方 issue #1621 的回复也是「该模块不符合规范，缺少必要的描述文件以及脚本」。
所以被刷的**不是合规模块 zip**——最常见三种：解压后选了文件夹（KSU 不支持文件夹）、
选了 `presets/` 里的 `bootanimation-*.zip`、或选了「全集包」。
日志里那三条 `Module installed successfully!` 恰恰说明 51.79 MB 的模块包**已经装成功**，
失败页显示的是累积日志，最后一条 error 来自随后那次误刷。

本版做了防呆：
- **唯一刷入包命名为 `FLASH-THIS-AuroraBootAnim-v1.2.0.zip`**，其余 zip 一律
  `NOT-A-MODULE-` 前缀；全集包根目录放 `000-先读我-DO-NOT-FLASH.txt`
- 模块包内新增 `HOW_TO_FLASH.txt`，明确「不要解压、不要刷文件夹」
- 新增 `verify_module.sh`：按官方规范逐项自检并直接告诉你能不能刷
- CI 新增断言：可刷包必须通过自检、全集包必须**不通过**
- 打包器 `selfcheck()` 与门禁覆盖官方规范：根目录精确 `module.prop`、六字段各一次、
  `id` 正则、`versionCode` 整数、LF、≤100MiB、路径合规、无符号链接、全 STORED、
  预设包不含 `module.prop`

## ② 动画全面重做（更炫酷）

360×800 / 30fps / 96 帧（进场 36 + 无缝循环 60），共用电影级分层管线：
numpy 径向辉光底 → 低分辨率光效层（放大+模糊）→ 全分辨率 HUD 细线层 → 逐字符标题。
新增进场能量汇聚 + 全屏光爆、同心冲击波、52 粒子能量流与拖尾、变形镜头炫光、
高亮核心、36 刻度环、扫描进度弧、四角角标、底部进度条。

三套母题：`aurora` 双螺旋能量流 / 六边晶核；`abyss` 心跳破碎环 / 血月裂隙 / 心电波形；
`minimal` 24 道射线星爆 / 同心环 / 扫描光带。预览视频章节卡改纯 ASCII + 渐变底，
修掉中文字体豆腐块。

## ③ 保留能力

预览视频（H.264 / 360×800 / 30fps / 13.3s）、零权限预览 APK、
临时 root 与软重启即时预览（`ctl.start bootanim` / `ctl.restart zygote`）、
三套预设切换与可回滚、Magisk 兼容包、raw 备用通道。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过；v3 签名有效；
`SHA256SUMS.txt` 覆盖 6 个交付物。`apk-assets` 分支同步发布资产备用通道。

边界：只换第二屏动画，第一屏 splash 不动；KSU 3.x 需 metamodule 才挂 `system/`；
部分厂商 ROM 有系统校验；OTA 前先卸载模块。`ctl.restart zygote` 会重载正在使用的 App。
**未做真机刷入、挂载、软重启与开机播放验证**。
