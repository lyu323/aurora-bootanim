# 调研来源与取舍

代码与全部动画帧均为本项目原创：Python 逐帧绘制、纯 Java 预览、纯 shell 模块，
未复制任何仓库源码、未使用第三方图片/音频/字体素材、未内置任何二进制工具。
以下列出参考的公开资料，以及被采纳或明确拒绝的做法。

## AOSP / 官方文档

- `bootanimation format`（AOSP 文档）：动画文件查找顺序
  `/system/media/bootanimation-encrypted.zip` → `/system/media/bootanimation.zip` → `/oem/media/bootanimation.zip`；
  zip 内为 `desc.txt` + `partN/` PNG 帧；首行 `WIDTH HEIGHT FPS`，后续行
  `TYPE COUNT PAUSE PATH [#RGBHEX CLOCK]`；`p` 可被启动完成打断、`c` 必须播完、
  `COUNT=0` 无限循环、帧需按序命名并依序写入 zip。本项目据此用
  `p 1 0 part0` + `p 0 0 part1`（不用 `c`，避免拖慢进系统）。
- Android 12 开机动画定制指南：`bootanimation` 是 init 启动的 native 进程，
  **zip 必须用 `zip -0` 存储模式**，PNG 尺寸须与 desc.txt 一致，帧名连续；
  `debug.bootanimation.path` 与 `ctl.start bootanim` 可做免重启预览。
  （v1.5.0 核实：该属性在 AOSP 源码中并不存在，曾据此设计的主通道已改为
  `post-fs-data` 阶段的 `mount -o bind` + `service.bootanim.exit 0`，参见文末小节。）
- 野火 Android 动画文档同样强调无压缩 zip、desc.txt 用 LF、避免多余空行与文件。

## 临时 root / 软重启即时预览通道

- Android 12 开机动画定制指南里的**实时预览测试**小节给出完整 AOSP 调试通道：
  `setprop debug.bootanimation.path /data/local/bootanimation.zip` 指定包、
  `ctl.start bootanim` 手动拉起、`setprop service.bootanim.exit 1` 停止；
  `bootanimation` 是 init 管理的 oneshot 服务，由 SurfaceFlinger 触发。
  → 本项目 v1.1.1 把这条通道做成 `aurora-preview.sh` / 模块 `bin/preview.sh` /
  预览 APK 卡片，用于「临时 root」与「软重启后也能看到动画」。
- 软重启（`ctl.restart zygote`）只重启 Android 框架层、不重启内核、不重走开机流程，
  因此正常开机动画不会出现；手动 `ctl.start bootanim` 是唯一不依赖硬重启的合规方式。
  → 脚本的 `--softreboot` 在播放后执行 `ctl.restart zygote`，并明确说明模块与配置保持。
- 该通道只写 `/data/local` 下临时 zip 与三个调试属性，不触碰 `/system`，
  也不需要 metamodule 挂载，正好绕开 KSU 3.x 的挂载依赖与厂商系统校验。

## 刷写失败排查补充

- KernelSU `userspace/ksud/src/module.rs`：
  `_install_module` 用 `zip_extract_file_to_memory(&zip_path, &PathBuf::from("module.prop"), ...)`
  读根目录 `module.prop`，`install_module` 失败时会 `println!("- Error: {e}")`；
  Rust zip 的 `FileNotFound` 显示即 `specified file not found in archive`。
- KernelSU 官方 issue #1621 的答复：「该模块不符合规范，缺少一些必要的描述文件以及脚本」。
- KernelSU issue #2595 与社区复现：新版管理器对 zip 布局更严格，
  把内层文件夹内容提取出来重新按根目录压缩即可安装，3.1.2 起放宽。
- 官方模块开发指南与 KernelSU Modules 开发者文档：模块 zip 根目录必须有 `module.prop`，
  `customize.sh` 可选且被内嵌 `update-binary` source；**KSU 模块不支持 Recovery 安装**，
  包内不需要 `META-INF`；`id` 正则、`versionCode` 十进制、
  ZIP ≤100MiB、条目 ≤20000、路径不含 `..`/反斜杠。

## 玩机社区

- 酷安《手把手教你制作开机动画》：PNG 建议 **24 位色深**、帧名位数统一且连续；
  压缩级别**必须「仅存储」**，否则播放失败；zip 权限 755；**包体积会影响卡第一屏时间**，
  过大甚至会「播成 PPT」；建议开机动画模块带预览功能避免反复重启调试。
  → 本项目采纳 RGB 24 位、STORED、连续编号、严格控制体积，并额外做了预览 APK。
- MT 论坛《自制开机动画》：该方法**只能替换第二屏**，第一屏 splash 强行刷极易变砖；
  建议帧率 20~24、不超过 30，动画 4~8 秒，包 ≤60MB；**OTA 升级前必须卸载模块**；
  卡开机可按音量减进 Magisk 安全模式卸载；ColorOS 13+ / HyperOS / OriginOS 校验更严格。
  → 本项目 FPS 24、总时长 2.5 秒、单套 ≤6.5MB，并把这些边界写进 README/WebUI。
- KernelSU 模块库「原神开机动画」：KernelSU 3.x 起自身不做挂载，
  模块 `system/` 要靠 **metamodule**（推荐 Hybrid Mount）；`/system/media` 是
  `/product/media` 软链，只有能跟随软链的 magic mount 才覆盖得到；
  确认挂上与否可对比 `stat -c %s /system/media/bootanimation.zip` 与模块内文件大小。
  → 本项目 `customize.sh` 只提示不阻断，`status` 打印两处大小便于核对。
- ColorOS 开机动画模块：WebUI 转换视频/GIF、由模块 systemless 挂载替换，
  **不直接改系统分区**；故障恢复用
  `adb shell su -c 'touch /data/adb/modules/<id>/disable'` 后重启。
  → 本项目采用同样的 systemless 路径与 disable 恢复说明。

## 明确不做

不改第一屏 splash、不刷 boot/vendor 分区、不 `setenforce 0`、不 `resetprop` 伪装机型、
不改温控/SELinux/ZRAM/CPU 频率、不注入 Zygote、不联网、不开机自启额外服务、
不加开机音频（避免音频权限与厂商差异）、不内置任何 so/jar/二进制工具。
社区常见的「禁用 cached_apps_freezer / 提高刷新率 / 关闭温控」等玄学调参一概不碰。
`check_safety.py` 会对其中关键字做发布门禁。

## 刷写失败排查（v1.2.0 新增）

- KernelSU 官方「模块开发指南」：模块就是 `/data/adb/modules` 下满足结构的文件夹，
  **不含 `module.prop` 就不被认为是模块**；`id` 必须匹配 `^[a-zA-Z][a-zA-Z0-9._-]+$`；
  `versionCode` 为整数；`ui_print` / `abort` 为安装器提供的函数；
  新装/更新模块默认放 `modules_update`，重启后生效。
- KernelSU Developer Portal「Releasing」给出模块仓库校验器逐项规则：
  `module.prop` 位于 ZIP **根目录**（≤64 KiB、UTF-8、stored 或 deflate）、
  六必需字段且重复键被拒、`id` 与登记一致、无绝对路径 / `..` / 反斜杠 / 加密条目、
  无两个条目解压到同一路径、只用 stored / deflate / deflate64 / LZMA / XZ。
- 「KernelSU Modules 发布流程」补充：ZIP ≤100 MiB、条目 ≤20000、压缩比 ≤200、
  模块脚本从自身位置推导目录而不写死安装路径、一个 Release 只能有一个模块 ZIP。
- GitHub issue tiann/KernelSU#1621「安装模块显示 specified file not found in archive」：
  维护者回复「该模块不符合规范，缺少一些必要的描述文件以及脚本」，
  并指出含 KSU 明确不支持的行为（`.replace` 方式）也会失败。
- 「元模块」文档：KSU 3.x 的 `system/` 挂载由 metamodule 提供（推荐 Hybrid Mount），
  普通模块不含 `metamodule=1` 时不会自己挂载。
- GitCode 模块开发笔记：`customize.sh` 在所有文件解包并应用默认权限后**被 source**，
  最简安装器就是把 `module.prop` / `customize.sh` 放在 ZIP 根目录；
  KSU 模块**不支持在自定义 Recovery 中安装**。
- 社区 LSPosed 安装失败日志显示 KSU 安装器是逐个 `inflating: module.prop`、
  `inflating: customize.sh` 地按名提取，缺失即报 "not exists / Failed to install module script"，
  与本次报错同源。

以上规则全部落进 `tools/pack_module.py` 的 `selfcheck()`、`check_safety.py` 与
`tools/verify_module.sh`；交付命名做防呆，避免用户把「全集包 / 动画素材 / 解压后的文件夹」
当成模块刷入。

## 模块原生能力对齐（v1.3.0 新增）

- KernelSU 官方「模块开发指南」的 `module.prop` 格式明确列出
  `updateJson= (optional)` / `actionIcon= (optional)` / `webuiIcon= (optional)`；
  并写明「其他模块功能如脚本、sepolicy 规则和 system.prop **无需 metamodule 即可工作**」，
  「KernelSU 的模块支持显示界面并与用户交互，请参阅 WebUI 文档」。
  → 这是本版 `updateJson`（管理器「更新」按钮）、`action.sh`（「执行」按钮）、
  `webroot/index.html`（`<>` 打开 WebUI）与 `service.sh` 兜底通道的依据。
- 「元模块」文档列出的标准模块文件包含 `service.sh`（late_start service）、
  `boot-completed.sh`、`action` 相关钩子，确认模块脚本属于官方支持的安装形态。
- 「一次性脚本」文档说明管理器在 root shell 中运行 `action.sh` 并展示输出、
  提供 `ASH_STANDALONE` / `KSU_MODULE` 等环境变量；「模块界面」章节指向 WebUI 文档。
  → `action.sh` 的轮换+预览输出与 `webroot/index.html` 的 `ksu.exec` 交互据此实现。
- KernelSU Developer Portal「Releasing」与「KernelSU Modules 发布流程」给出
  `module.prop` 根目录、六必需字段、重复键被拒、≤100 MiB / ≤20000 条目等校验规则；
  本版把 `update.json` 的版本码与 `module.prop` 一致性、`zipUrl` 必须指向唯一可刷包
  也写进 `check_safety.py` 门禁。
- AOSP / 社区开机动画定制给出的 `debug.bootanimation.path` + `ctl.start bootanim`
  调试通道，配合 `init.svc.zygote` 状态检测，用于「软重启不重走开机流程」时手动拉起
  第二屏动画；这是脚本与属性层面的行为，不触碰 splash / boot 分区。

以上均为只读资料与官方规范引用，本项目不含任何来自上游的二进制或闭源模块。

## 按钮图标与开机完成钩子（v1.4.0 新增）

- KernelSU 官方「模块开发指南」的 `module.prop` 格式列出 `actionIcon= (optional)` /
  `webuiIcon= (optional)`，与 `updateJson=` 一样属于官方可选元数据字段。
  → `tools/gen_icons.py` 用纯 PIL 生成 96×96 RGBA PNG，打包为 `icons/action.png`
  （循环箭头 + 播放三角）与 `icons/webui.png`（菱形晶核），不引入外部素材。
- 「元模块」文档列出的标准模块文件包含 `boot-completed.sh`（启动完成脚本），
  与 `service.sh`（late_start service）同属官方支持的模块脚本形态。
  → 本版 `boot-completed.sh` 在 `sys.boot_completed=1` 后补一次调试属性对齐并写 `boot.state`。
- 「KernelSU Modules 发布流程」与 Developer Portal「Releasing」的
  `updateJson` / `versionCode` 递增规则继续由 `check_safety.py` 门禁校验。

以上均为只读资料与官方规范引用，本项目不含任何来自上游的二进制或闭源模块。

## v1.4.1 完善依据

- GitHub Docs「About large files on GitHub」：仓库内单文件超过 100 MB 会被拒绝推送；
  这解释了上一版 `Sync release assets to apk-assets` 在 push 步骤失败的原因。
  本版把 Magisk 兼容包拆成独立 Release 资产，全集包控制在 ~54MB，
  同步工作流另加 >95MB 资产的排除与 `RAW_CHANNEL.txt` 说明。
- KernelSU 官方模块指南与一次性脚本文档确认 `action.sh` 在 root shell 中运行、
  WebUI 通过 `ksu.exec` 与模块交互；本版把 WebUI 内联诊断命令抽成 `bin/diag.sh`，
  两种入口共用同一白名单脚本，避免长命令在 WebView 内的转义差异。

## 开机动画真实路径与早期挂载（v1.5.0 新增）

- AOSP `BootAnimation.cpp` 的候选路径数组（Android 10+）：
  `/apex/com.android.bootanimation/etc/bootanimation.zip`、
  `/product/media/bootanimation[-dark].zip`、`/oem/media/bootanimation.zip`、
  `/system/media/bootanimation-encrypted.zip`（`vold.decrypt=1`）、
  `/system/media/bootanimation.zip`；按数组顺序取第一个 `access(..., R_OK)` 成功的。
  `bootanimation_main.cpp` 只读 `debug.sf.nobootanimation`；**全文没有
  `debug.bootanimation.path`**。AOSP `FORMAT.md` 的调试技巧是覆盖 zip 后
  `setprop service.bootanim.exit 0` 再 `setprop ctl.start bootanim`。
- SurfaceFlinger 的 `StartPropertySetThread` 先写 `service.bootanim.exit=0`、
  `service.bootanim.progress=0`，再 `ctl.start=bootanim`；WMS 在启动完成时写
  `service.bootanim.exit=1`，BootAnimation 的 `checkExit()` 读到 1 即退出。
  → 手动拉起前必须先清退出标志，否则动画立刻结束。
- KernelSU 官方「救砖」文档：`on_post_fs_data` 阶段在**开机动画前**；
  「Difference with Magisk」文档确认 `post-fs-data.sh` 语义一致、
  `service.sh` 为 late_start 非阻塞阶段，并额外提供 `post-mount` / `boot-completed`。
- KernelSU 模块库「原神开机动画」：KSU 3.x 的 `system/` 需要 metamodule 才挂载，
  `/system/media` 常是 `/product/media` 的软链，只有 Hybrid Mount 能跟随；
  并明确「只写 `/system/media`，不要往模块里加 `product/`」。
- Magisk Module 的「Custom Bootanimation」：用 `post-fs-data.sh` 在系统启动时
  **bind-mount** `bootanimation.zip`，动态判定分区，宣称不需要 meta-overlayfs /
  magic mount，Android 15/16 实测；「Mi Boot Replacer」同样用 root 级 bind-mount。
- 社区排查经验：`strings /system/bin/bootanimation | grep bootanimation.zip`
  是定位这台机器真实候选路径的可靠手段；国产 ROM 还可能用 `/my_product`、
  `/vendor/media`、`/cust/media` 等私有路径。

以上为公开规范与社区实践引用，本项目不含任何来自上游的二进制或闭源模块。
