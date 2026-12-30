# 极光开机动画 AuroraBootAnim v2.1.0

**专修「硬重启 / 完整重启后开机动画没效果」。画面与 v2.0.0 一致，不动帧生成器。**
同固定证书 `117a6c81…7d40`，预览 APK 可直接覆盖安装；模块 versionCode 200 → **210**。

## ① 重启不生效的三个真因

v2.0.0 把「开机完成后禁播」做成了系统级保证，但**开机那一次能不能播**反而留了三个洞：

1. **「大小相同就跳过」误判**。`mount.sh bind_all` 用 `stat -c %s "$f" == stat -c %s "$ZIP"` 判断 metamodule 是否已挂同一文件，相等就跳过本次 bind。v2.0.0 引入原厂回填 / systemless overlay 后不再可靠：原厂包可能与自研包恰好同大小、overlay 挂的可能是上一次的旧预设、或回填层还没拆干净——**任何一次误判都让开机早期不执行 bind，结果就是硬重启后仍播原厂动画**。
2. **开机前那一次机会没有自检**。`post-fs-data.sh` 挂完就结束，没有任何记录能回答「自研包到底挂上没」。所以之前几轮只能靠猜。
3. **禁播开关可能在动画播放途中被置 1**。`release.sh` 一被调用就置 `debug.sf.nobootanimation=1`（KSU 的 `boot-completed.sh` 触发时机因 ROM 而异，或用户在开机阶段点了「立即收尾」）；`service.sh` 的常驻看门也会在 `bootanim` 未运行时把它置 1。若 late_start service 跑在 bootanim 之前，本次开机动画直接被掐掉——用户感受到的同样是「重启没效果」。

## ② 修复

- **内容指纹替代大小**：`sig()` 用 `cksum`（Android toybox 自带，CRC+字节数），不可用时回退大小。非强制模式下只有指纹真的一致才跳过。
- **开机早期强制重挂**：`post-fs-data.sh` 改调 `mount.sh bind-force`（先拆本模块旧层再逐个 bind，不叠加），不再靠启发式跳过。仍只 bind 到 `paths.state` 探测出的真实文件、不新建、不 remount 分区。
- **挂完立刻自检**：新增 `mount.sh verify-boot`，逐个真实路径比对指纹，写 `early.check` 的 `bound_ok=N/M`；诊断与 WebUI 可见。
- **两处开机完成门控**：`release.sh` 与常驻看门都只在 `sys.boot_completed=1` 时才动禁播标志，绝不在动画播放途中掐掉本次开机；看门还只在 `bootanim` 未运行时复位，不打断主动预览。
- **原厂回填也改指纹**：`release.sh` 的二次巡检与回填不再用大小相等猜测，避免误拆/误盖系统自己的 overlay。
- **新增 `bin/verifyboot.sh`「检查重启生效链」**：一次输出 `preset`、`source_sig`、`early.state`、`bind.at`、`early.check`、`release.state`、各真实路径当前是「自研/原厂」、`live_match`，并给出结论与处理建议（post-fs-data 未执行 / bound_ok=0 / 正常收尾 / 中间态）。WebUI 加同名按钮，一键诊断附 `early_check` 与入口。

## ③ 保留能力

v2.0.0 的三层保证（官方禁播开关 / 原厂回填 / 常驻低频看门）、v1.9 的跨框架统一收尾与 preview trap、v1.8 的轻量护栏、v1.5 的早期 bind、4 套 WebUI 切换、`▶执行`、软重启播放、临时 root 预览、`updateJson`、Magisk 兼容包与 raw 备用通道全部保留。

## 核验

`bash build.sh` 本地 BUILD SUCCESSFUL；门禁通过（新增 8 条硬重启生效链断言）；CI 追加同批断言并本地完整复现 Verify；v3 签名有效；`SHA256SUMS.txt` 覆盖全部交付物。

边界：第一屏厂商 logo / splash 分区不在替换范围；`post-fs-data` 不执行时（安全模式 / late-load / 模块被禁用）开机动画不会换，`verifyboot.sh` 会直接给出这个结论；厂商 ROM 若有私有 bootanimation 实现，由原厂回填兜底但可能忽略官方开关；OTA 前先卸载模块。**本次修复仍未做真机完整重启逐次验证**，装上后请完整重启一次，再点「检查重启生效链」看 `early_check` 是否 `bound_ok>0`、结论是否为「✔ 正常」。
