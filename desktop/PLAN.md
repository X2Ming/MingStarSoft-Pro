<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X2Ming -->

# MingStarSoft (MSF) Desktop · Lab 0.9.1 beta · U Point 4 + Photo

## Windows 启动动画（已接入）

- 独立无参数启动时，WPF 在画布上绘制深底白星。主星转四圈，最后一圈缓慢回正。黑斑在星体表面扩散汇合，眼睛变白，星角逐渐贴合原版 2D 图标。缩小归位持续约 1.96 秒（`3.04s–5.0s`），说明文字跟随淡入。全程 5.0 秒，静音，不依赖视频或浏览器。
- 按 Esc 或点击时，立体星从当前姿态收成液滴，再铺展为平面图标并归位，最多用时 0.30 秒。已转为平面图标时只完成归位。菜单和打开按钮始终可用，开始本地读取时立即让位给真实进度和取消操作。Photoshop 菜单入口（`--from-ps`）在后台读取的同时播放动画，收尾时交接给真实进度卡片或就绪预览。直接打开工程、TIFF 和 Lab 不播放动画。
- 系统关闭动画、远程桌面、高对比度、低内存模式或硬件条件不足时显示静态图标。播放过程中连续出现慢帧也会提前收尾。
- 构建后用 Windows PowerShell 运行 `desktop/tests/startup-window.ps1` 检查转速、黑斑覆盖、图标位置、跳过、降级与进度交接。

## 本地工程导出到 Photoshop

- 打开本地星野工程（`.msf` 或 `.starsoft`）或双 TIFF，点击右上角「分层导出到 PS」。Photoshop 按源尺寸和色彩配置新建独立的 16 位文档，保留分层结果。文档由用户自行保存。
- 本地普通照片及其工程使用「导出到 PS」，在新文档写入一张合成结果层。两种入口均使用 `action: "new"`。如需 TIFF，选择「文件 → 导出 16 位成片 TIFF…」。
- 从 Photoshop 读取的图层仍可返回原文档。离线工程不能通过 `update` 覆盖原组。
- 后续可评估独立的「写入当前 PS 文档」操作（`action: "attach"`），核验激活文档的尺寸、位深、RGB 配置与选区状态后，在顶层新建自包含的结果组，保留原有图层。

## 217e713 之上的本地合并版

- Windows 的 WPF 和 macOS 的 AppKit 共用 worker.cjs、filters.cjs、presets.cjs 及 plugin/engine.js。发布时先由 scripts/build.cjs --standalone-only 生成 MingStarSoft.psjs。桌面构建重新生成 controls.json，勿直接修改生成文件。
- filters.cjs 管理步骤、滤镜和子蒙版。① 的 inCurveMode / outCurveMode 取 0 滑块、1 自定义、2 旧叠加。无字段且有自定义曲线的旧配方继续用 2。两套分档分别为 graded / mag* 和 curveGraded / curveMag*。不同方式在每颗星的位置按银河权重混合。
- ranked-stars.cjs 维护共享原始候选、积分亮度排名、去重、常规与极细分类及空间索引。每层只保存 boost 或 soft 前缀的 Range、Count、Fade、Fine。Range 取 0–10000，Count 非负时优先，两个值均为 -1 时用旧门槛。跟随、手动和子蒙版在原排名上生效。实际命中和分布信息随渲染回传，range.bin 是临时显示数据。
- StarRange.cs 和 macos/Sources/StarRange.swift 负责计数、过渡、直方图与画布标记。range-draft.cjs 缓存星点贡献，frame-cache.cjs 对比前后范围并刷新相关分块。每次连续调整只保留最新待处理请求，松手精算后提交历史。interactive.cjs 管理预览，导出仍经完整渲染路径。
- photo.cjs 使用单图 mode=photo，仅需 in-* 数据。独立的光照图用于扩散，按原始尺寸分带合成。Photo.cs 和原生 Mac 界面共用 pf* 参数、子蒙版与历史。通用柔焦和星点柔焦互不套用参数。
- 光学柔焦对宽星晕中星核边缘的过渡用 shoulderFit 标志区分。旧历史按原配方打开。精确选星、独立曲线及宽晕过渡由 worker 的 schema 函数决定 v5 写入。Mac 构建、运行依赖和限制见 macos/开发说明.md。

## U Point 4 开发说明

- 桌面端 Filters.cs 管理三步滤镜、参数投影和深复制。filters.cjs 统一校验所属步骤、处理顺序和历史签名。旧工程允许继续使用原局部配方。
- zone-masks.cjs 为缩星按行求范围，selection.cjs 按星点标识合并加减选。worker.cjs 和 bands.cjs 共用渲染顺序，光学合成由 optical-mix.cjs 实现，原像素预览与增量更新由 frame-cache.cjs 实现。
- 没有子蒙版时全图生效。只有减选时从全图扣除。加减混合时，权重为最大加选权重乘以一减最大减选权重。单个滤镜最多 32 个点或线。
- plugin/engine.js 中的柔焦镜生成共享径向采样表。非满强度的明亮宽星采用平滑过渡，旧快照不启用该改动。OpenCL 对受支持参数使用同一采样表。
- 新配方使用 v4 历史和独立用户目录。跨机交接请保留完整目录与工程文件。下方旧版设计记录中的路径与功能描述以对应版本为准。

此版在 0.9.0 桌面端内加入 05 的 InDe 1.0.3。程序目录和 Lab 目录并列，开发构建从 Source/desktop/dist 向上查找同一份 Lab。原 Photoshop 侧栏保留自己原有的版本号。

## 输入与编辑

- 主界面的 Lab、单个 TIFF 启动参数、--lab 和 --lab-ps 都打开 LabWindow。当前双图工程可以快照原图。读图时保留原始 RGB 数值、DPI 和嵌入 ICC，无 ICC 时按 sRGB 解释。单张输入须为每边至少 8 像素、最长边 65535 像素以内、总像素不超过 320000000 的 8 / 16 位 RGB 平面 TIFF。Photoshop 的透明输入请写回原文档。
- Lab.cs 负责独立作业、分带读取、子进程进度、取消、预览、精确重组及向编辑器交接。lab_runner.py 从指定的本地后端加载模型，生产构建由 Lab/InDeBackend/runtime/python.exe 以隔离模式运行。输入按 256 行分带。InDeConv、InDeNoise、InDeStars 可单独执行，串联时保持这一顺序。局部预览用选区估算参数，完成全图后的原大检查直接读全图输出。
- 同时只运行一个模型。512 像素重叠推理，浮点结果按带融合，按需读写中间帧。超宽画面沿较短方向分配累加器。超过 1600 万像素时使用短生命周期的文件映射和顺序写入，避免浮点图像常驻内存。自动模式下设备异常回退 CPU，当前步骤从首块重算。用户可选仅 CPU。
- 默认为 05 的星点与无星结果。在线性减淡模式下，可另建逐通道精确相加的配套背景。此开关不改变模型，不适用于滤色或透明输入。不透明输入完成全图分离后可将双层送入原编辑器，保存 `.msf` 工程（向下兼容旧版 `.starsoft`）。要在 Photoshop 继续联动，应先写回，校验与重新捕获成功后再进入精调。
- 目录使用 %LOCALAPPDATA%\\MingStarSoftDesktop\\0.9.1-Lab-U4（首次启动自动迁移旧 StarSoftDesktop 数据），仍支持原有临时目录与内存偏好。构建、检查和打包方法见开发包根目录的 00-跨机开发.md。历史路径仅适用于原开发环境。

## 0.9.0 设计记录

0.9.0 基于 01 包中 beta@3752759 的完整工作副本，包含 0.8.10 未提交的 UPoint.cs 和 upoint.cjs。下文相对路径以 desktop 为起点，原版说明和验收记录保留在 ../../baseline/StarSoft/Source/desktop。

## 日常流程

1. 启动 MingStarSoftDesktop.exe。通过「文件」打开有星原图与去星背景两张同尺寸 TIFF，或从 Photoshop 读取已选图层。也可把 `.msf` / `.starsoft` 工程拖到程序图标。星点图加背景可使用 --stars，两张完整照片使用 --pair。
2. 快速模式适合先看整体。分步模式从当前快速参数起步，两个模式此后独立。输出只包含当前步骤和之前的处理，含柔焦的成片应在第③步导出。旧快速工程保留当时的星数上限。
3. ① 分区缩星可看银河蒙版，分开调整内外缩星与高级曲线。D 细星方案保持可选。启用按亮度分档后，以原始星表为准，主星至极暗碎星建议从 5、30、72、100、135 试起。核色恢复与过渡可从 65 试起，优先用未饱和星肩。没有可靠颜色时自动减弱。
4. ② 亮星强化可以保留紧致或饱满风格。无启用正区域时全图强化，启用正区域后只强化选中集合。支持纯黑蒙版回 PS 手刷。③ 光学柔焦保留经典、PSF 和 1–4 号柔焦镜。全局先设 2 号，切到「局部选星」，右键主星选「新建单星替换」，点 4 号，调节不透明度 Op。按住 M 看权重，点「原像素核查」比较全局和当前结果。
5. ②、③各自最多保存 32 个对象，点线可混用。区域可复制、分组联动、单独启停或删除。Ctrl 拖动分离取样位置，Alt 拖动旋转，方括号调整大小，H 切换轮廓。Lm、Chr 调整自动选星相似度，Df 调整点的边缘扩散。强制加入绕过自动筛选和羽化，仍受当前区域开关与 Op 约束。右键可恢复自动判断。
6. 按住画面看当前步骤前的图并平移，松开恢复。数值左右拖动，Shift 细调，双击输入，Enter 确认或 Esc 退出。Ctrl+Z、Ctrl+Y 或应用内历史抽屉回退和重做。个人预设使用 Ctrl+Shift+P。带位置的跨图预设先提示，清除原星绑定并停用迁移区域。
7. 从 PS 读入时可「分层返回 PS」，再次返回选「更新柔焦」或「新建结果组」。从磁盘打开星野工程时可「分层导出到 PS」。重开 PSD 后选中带 [MSF:…]（兼容旧版 [SS:…]）标记的结果组或其受管柔焦层再次读取。保留组标记及本机数据目录。只有核验成功才允许更新。修改缩星、强化或图层结构后另建结果组。

## 工程实现与复验入口

|阶段|实现|验收入口|
|---|---|---|
|局部选星和替换|StarSelection.cs、UPoint.cs、selection.cjs、optical-mix.cjs 共享点线取样。按完整端点的权重积分，细则见 DESIGN-0.9.0.md|v3-selection、upoint、v3-geometry、v3-multi、v3-window|
|缩星与颜色|../plugin/engine.js 统一亮度等级、星肩估色与柔焦接口。未启用时走原路径|v3-grades、原引擎测试、../../Research/Optics|
|速度与交互|frame-cache.cjs 复用星表与局部端点，bands.cjs 按内存分带，gpu.cjs 执行适用的双精度 OpenCL 运算，Viewport.cs 和 Interaction.cs 接收最新帧|v3-accelerate、v3-dirty、v3-memory、v3-stability、v3-interaction、bands、gpu|
|保存与往返|Projects.cs 保留旧记录，presets.cjs 管理个人预设，ps-plan.cjs 与 photoshop.js 交换分带摘要，PhotoshopEdit.cs 编排回写和取消。见 REEDIT-0.9.md|v3-presets、v3-presets-ui、v3-ps-choices、v3-host-layers、v3-ps-prepare、v3-reedit、native-pair、native-reedit|

## 内存、数据与构建

- 预览倍率显示在底栏。分带的全局预览是降采样估算，原像素核查和导出按原尺寸重算。首轮测星、前两步重算和全局换镜耗时单列。单星端点缓存上限 12 MiB，星表磁盘预算 768 MiB。显卡不可用时走 CPU。原生 WPF 无需 WebView。
- 单边上限 65535，像素总数不超过 3.2 亿。超过 8000 万像素必须分带。内存 8 GB 级别时 1600 万以上也分带。开启「优先节省内存」后下次读取强制分带，扫描最多两个线程。「文件 → 性能与临时目录」可改暂存盘。300 MP 建议为程序单独预留约 20 GB，再为最终文件与 PS 暂存留量。
- 默认数据在 %LOCALAPPDATA%\MingStarSoftDesktop\0.9.1-Lab-U4，和旧版隔离（首次启动自动迁移旧 StarSoftDesktop 数据）。环境变量 STARSOFT_DATA_ROOT、STARSOFT_SCRATCH 和 STARSOFT_LOW_MEMORY=1 供自定义和验收使用。工程自带原始快照与编辑历史。PS 的本机关联不随工程授权迁移。
- 使用 01 附带的 Windows x64 Node v24.16.0、.NET Framework 4.x csc 和本仓库的 Koffi。改动共享引擎时，先从 Source 执行 node scripts/build.cjs --standalone-only，再在 desktop 运行 powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build-desktop.ps1 -BundleNode。正式压缩包只按 ../../tools/package.ps1 的清单生成。
- 本轮不覆盖安装，不改 PS 菜单，不提交或推送 Git。各阶段结果、复验命令、输出路径和已知限制见 VALIDATION.md。
