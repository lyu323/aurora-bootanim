# 安全边界

## 动画帧

- `tools/gen_frames.py` 纯确定性函数生成，输入只有主题名与帧序号，无网络、无外部素材、无随机种子；相位只用 2π 整数倍周期函数保证无缝循环
- 输出 PNG 为 RGB 24 位、360×800，desc.txt 为 LF、FPS=30，96 帧、帧编号 `00000.png` 连续
- bootanimation.zip 全 ZIP_STORED；`check_safety.py` 逐套校验：
  ZIP 完整、全存储模式、desc.txt 格式、分段目录存在、帧编号连续、首尾帧 RGB 与尺寸、≤60MB

## 模块包格式（刷写失败修复）

`tools/pack_module.py` 按 KernelSU 官方规范一次性写 zip：根目录 `module.prop`、
无 `META-INF/`（KSU 不支持 Recovery 安装、自带 installer）、不二次追加、
不使用符号链接，条目权限统一 0644/0755，全部 ZIP_STORED。
`system/media/bootanimation.zip` 预置，安装即生效。
门禁模拟 ksud 的 `zip_extract_file_to_memory("module.prop")` 与 KernelSU Modules
的包检查（路径合规、无符号链接、压缩比、100MiB / 20000 条目、id/versionCode）。
Magisk 兼容包只额外增加两个纯文本 META-INF 条目，不含任何二进制。

## 模块

- 全部脚本为文本：`module.prop` / `*.sh` / `*.conf` / `*.html` / META-INF 入口；
  `module.prop` 的 `updateJson` 是 KernelSU 官方可选元数据字段，**由管理器读取**用于显示
  「更新」按钮，模块脚本本身不联网；门禁对该 URL 行单独豁免，其余文本仍查 `http(s)://`
  二进制内容**只有 4 套 `presets/bootanimation-*.zip`**（即动画 PNG 资源）与 2 个按钮图标 PNG
- `customize.sh` 只在模块目录内准备 `system/media/bootanimation.zip`（systemless 覆盖），
  并把安装前原动画备份到 `/data/adb/aurora_bootanim/backup/`
- `bin/bootanim.sh` 预设白名单 `aurora|abyss|minimal|nebula`，路径硬编码；`revert` 写回备份或删除覆盖文件
- `uninstall.sh` 只清理自身配置目录；系统分区从未被直接改写，模块移除即恢复
- v1.3.0 起新增官方允许的 `service.sh`（late_start service，脚本无需 metamodule 即可工作）：
  v1.5.0 起不再设置任何不存在的调试属性：安全模式/晚加载时补一次早期 bind，
  `SOFTBOOT_GUARD=1`（默认）时再以每 3 秒一次 `getprop` 的极轻循环监听软重启。v1.4.0 改为**双信号**
  （zygote pid 变化 / `init.svc.zygote` 恢复）+ 25s 冷却防重复播放；三档
  `1` 常驻 / `2` 限时 10 分钟 / `0` 关闭（WebUI 可切），每 30s 写一次 `guard.state` 心跳。
  关闭后 service.sh 只做一次补挂即退出。早期 bind 在 `post-fs-data.sh`（见下），
  不新增二进制、不联网、不写系统分区
- `boot-completed.sh` 是官方标准模块文件：开机完成后只记录真实路径/bind 状态到 `boot.state`，非常驻
- `icons/action.png` / `icons/webui.png` 由 `tools/gen_icons.py` 纯 PIL 绘制，对应
  `module.prop` 的官方可选 `actionIcon` / `webuiIcon` 字段；门禁校验 PNG 头与字段存在性
- `action.sh`（管理器「执行」按钮）与 `webroot/index.html`（WebUI，使用官方 `ksu.exec`）
  只调用本模块 `bin/` 下白名单脚本；动作配置 `ACTION=` 取值受白名单约束
  （`cycle` / `apply:*` / `preview:*` / `softboot:*` / `status` / `diag` / `bind` / `unbind`），预设名限定四套
- `bin/softboot.sh` 用户主动点击才执行：一次性后台任务等框架回来后播一次动画并退出，
  非常驻服务；只写 `service.bootanim.exit` / `ctl.start bootanim` 与 `ctl.restart zygote`
- `bin/preview.sh`（= 独立 `tools/aurora-preview.sh`）走 AOSP 官方调试顺序：
  只把 zip 复制到 `/data/local/aurora_bootanim_preview.zip`（chmod 0644），
  `mount -o bind` 到探测出的真实动画路径，再 `service.bootanim.exit 0` →
  `ctl.start bootanim`，播完 umount 一层并置 `exit 1`；
  `--softreboot` 追加 `ctl.restart zygote`（用户主动点击才执行）。
  不刷模块、不 remount、不改 `/system`、不需要永久 root，一次性临时授权即可
- v1.4.1 新增 `bin/diag.sh`：纯只读诊断（getprop / pidof / 读自身配置与状态文件 +
  调用 `bin/bootanim.sh status`），不写系统分区；WebUI 的「一键诊断」与终端共用同一脚本
- v1.4.1 的 WebUI 执行动作下拉把 `ACTION=` 写入 `action.conf`，取值来自页面内固定选项，
  由 `action.sh` 白名单分支消费；预览时长只影响 `bin/preview.sh` 的秒数参数
- v1.5.0 新增 `post-fs-data.sh` + `bin/mount.sh`：开机动画前探测真实路径后用
  **`mount -o bind`**（只读 bind 到已存在的文件，不是 `remount rw`）覆盖动画包；
  不改分区内容、不改 SELinux 标签（源文件位于模块 `system/` 下，安装器已设
  `u:object_r:system_file:s0`）、不联网、不装二进制、不 sleep 不循环。
  挂载只在内存中，重启自动消失；`uninstall.sh` / `revert` / WebUI 主动 `umount` 回滚。
  `service.sh` 已移除对 AOSP 不存在的 `debug.bootanimation.path` 属性的依赖。
- 门禁禁止 `setenforce` / `resetprop` / `mount -o rw,remount` / `dd if=` / `insmod` /
  `splash.img` / `curl` / `wget` / `http(s)://` 等模式（**剥离 shell 注释后**检查，避免文档措辞误判）

## 预览 APK

- 清单**零 `uses-permission`**；无 `<service>` / `<receiver>` / `<provider>`；
  无 assets、无 native so、无联网字符串
- 动画由 `PreviewView.onDraw()` 纯 Canvas 实时重绘，Handler 只在 View 附着窗口时循环，
  脱离窗口立即停止；不做文件读写
- 新增「临时 root / 软重启即时预览」卡片：仅在用户点击后做一次
  `Runtime.exec(["su","-c",cmd])`，`cmd` 完全由内部常量拼成（预设名来自内部数组），
  不接受任何用户输入或外部路径；未授权时只读展示，不重试轰炸

## 仍然存在的风险

- `ctl.restart zygote` 会软重启框架（正在用的 App 会重载），属于用户主动触发的预期行为。
- **卡开机风险客观存在**：分辨率/压缩方式/厂商校验任一不满足都可能不显示甚至卡 logo。
  已按社区规范逐项规避并给出安全模式恢复说明，但**未在真机验证**。
- KSU 3.x 需 metamodule 才挂 `system/`；本版改用 `post-fs-data` 阶段的 systemless bind，
  不依赖挂载，但 vivo/OriginOS 等仍可能因系统校验或私有 bootanimation 实现而无效。
- 安全模式 / late-load 下 `post-fs-data.sh` 不会执行，bind 不生效，诊断会明确提示。
- 第一屏厂商 logo / splash 分区不在替换范围，属系统硬边界。
- OTA 前必须卸载模块。SHA-256 只证明文件与本仓库 CI 构建一致，不等于安全审计结论。
- v1.6.0 起 `check_safety.py` 会 import `tools/gen_frames.py` 用 numpy 数值验证
  part1 循环无缝（端点差 <0.5、回环跳变不突兀）；这是构建期只读计算，
  不影响模块内任何脚本与运行时行为。
- v1.7.0 防误触发：`config/bootanim.conf` 默认 `SOFTBOOT_GUARD=0`（自动播放关闭）；
  `boot-completed.sh` 在开机完成后 `umount` 掉早期 bind 并 `service.bootanim.exit 1`，
  使亮屏/解锁/SurfaceFlinger 重启时不再出现自研动画；下次完整开机 `post-fs-data.sh`
  自动重挂。`service.sh` 开启守护时只认完整软重启周期；`preview.sh` 加互斥锁并严格收尾。
  门禁对以上 8 点均有断言。
- v1.8.0 轻量化：`tools/gen_frames.py` 对底色与最终混合结果做色阶量化、
  以 `optimize=True, compress_level=9` 编码 PNG；这些是构建期绘制参数，
  不改动模块内任何运行时脚本。门禁新增单帧均值 <90KB / 峰值 <105KB /
  单套包 <8MB / 平均帧间差 <4.0 的防卡顿断言。
- v1.9.0 跨框架收尾：`bin/release.sh` 是唯一幂等收尾入口，由 `service.sh`
  （late_start service，KSU/Magisk/APatch 通用）等待 `sys.boot_completed=1` 后调用，
  `boot-completed.sh` 只是 KSU 上的加速通道，`uninstall.sh` 与 `preview.sh` 的
  `stop()` 同样调用它。收尾只做：umount 记录在 `preview.bound` / `bind.state`
  里的本模块 bind 层、清 `preview.lock`、`service.bootanim.exit 1`、写 `release.state`；
  二次巡检仅在本次确实存在本模块 bind 层时才对探测路径额外 umount，绝不碰系统
  自己的 overlay。`preview.sh` 用 `trap` 保证异常退出也收尾。
  `customize.sh` 覆盖安装时强制 `SOFTBOOT_GUARD=0` 并清理旧状态。
  门禁对以上各点、以及「守护不得含 zygote 抖动判定」均有断言。
- v2.0.0 官方禁播开关与回填：`post-fs-data.sh` 在开机动画前置
  `debug.sf.nobootanimation 0` 并拆 `restore.bound` 层；`release.sh` 开机完成后置
  `debug.sf.nobootanimation 1`，并用 `$CFG/backup/bootanimation.zip` 对"拆完 bind 后
  仍等于自研包大小"的真实路径 bind 一层原厂文件（记 `restore.bound`）。
  回填只在安装期备份存在时发生，且只针对 `paths.state` 探测出的真实文件；
  二次巡检仅在本次确实存在本模块 bind 层时才动，绝不碰系统自己的 overlay。
  `service.sh` 常驻低频看门（30s 一次、`watchdog=on`）在 bootanim 未运行时复位
  两个标志；`preview.sh` / 独立预览脚本播放前临时置 0、`stop()` 置回 1。
  `uninstall.sh` 与 `customize.sh` 拆回填层并复位开关 0。
  门禁对以上各点均有断言。
- v2.1.0 硬重启生效链：`mount.sh` 的 `sig()` 用 `cksum`（toybox 自带）
  生成 CRC+字节数指纹，不可用时回退 `stat -c %s`；`bind-force` 先 `unbind_all`
  拆本模块旧层再逐个 bind，`verify-boot` 只读比对指纹并写 `early.check`。
  `post-fs-data.sh` 依次调用 `bind-force` 与 `verify-boot`。
  `release.sh` 开头检查 `sys.boot_completed=1` 才继续（否则不拆不置、直接退出），
  二次巡检与 `restore.bound` 回填同样用指纹；`service.sh` 看门只在
  `cur_boot=1` 时巡检两个标志。`bin/verifyboot.sh` 纯只读探测 + 自身状态文件，
  不挂载、不 setprop、不联网、不写系统分区。门禁对以上各点均有断言。
- GitHub 仓库单文件 100MB 上限：Magisk 兼容包单独发布，全集包保持 ~54MB；
  备用通道工作流会排除 >95MB 资产并写 `RAW_CHANNEL.txt` 说明。
