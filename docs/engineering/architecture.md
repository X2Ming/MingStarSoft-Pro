<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X_ming · github.com/X2Ming -->

# 系统架构与模块职责

[工程文档首页](README.md) · [UI 图册](ui-guide.md) · [协议和文件](contracts.md) · [决策与维护](development.md)

**适用范围**　MingStarSoft (MSF) Desktop 0.9.1 · U Point 4 · Photo R1.1，分支 `beta-photo-r1`，计算与交互基线 `dd2c102`，滤镜列表采用 [R1.1 UI 排布](ui-guide.md#filters)。图示按源码描述调用关系。Windows 有运行截图，macOS 部分依据源码和构建脚本。

## 1　进程与依赖

![桌面主进程连接 Photoshop、Lab 与 Node 工作进程，任务目录承担像素交换](diagrams/runtime.svg)

[打开矢量图](diagrams/runtime.svg)

应用在本机运行。桌面窗口负责响应操作和选择文件。每次打开编辑任务，窗口把输入写入任务目录，启动 Node 工作进程。第一次 `render` 在该进程内创建 `Session`，后续操作复用当前图像、星表和阶段结果。控制消息走标准输入和输出，大块像素与选星数据用文件传递。用户可以只用本地文件编辑和导出。

| 边界 | 拥有的状态和职责 | 实现入口 |
|---|---|---|
| Windows 桌面进程 | WPF 窗口、当前参数、历史选择、画布、显示色彩转换、文件操作和进程生命周期 | [MainWindow](../../desktop/MingStarSoftDesktop.cs#L928) · [WorkerHost](../../desktop/MingStarSoftDesktop.cs#L678) |
| macOS 桌面进程 | AppKit 窗口、交互、图像读写、与同一计算协议对接 | [MainWindowController](../../desktop/macos/Sources/MainWindowController.swift) · [WorkerHost](../../desktop/macos/Sources/WorkerHost.swift) |
| Node 工作进程 | 校验参数，持有 `Session`，安排选星、计算、预览、历史提交与输出准备 | [会话](../../desktop/worker.cjs#L462) · [分派器](../../desktop/worker.cjs#L1627) |
| 工作线程 | 并行扫描或处理瓦片。每批结果按输入索引收集，全部完成后释放线程 | [tileWork 与 sweep](../../desktop/worker.cjs#L144) |
| Photoshop 宿主 | 桌面端生成临时 `.psjs`，宿主读写文档与图层，核对任务和回执 | [Windows 桥接](../../desktop/MingStarSoftDesktop.cs#L544) · [Mac 桥接](../../desktop/macos/Sources/PhotoshopBridge.swift) · [宿主脚本](../../desktop/photoshop.js) |
| 可选 Lab 进程 | 从单张图做本地推理、局部预览或整图分层。生成完整星点与无星背景后可交给精调 | [Lab.cs](../../desktop/Lab.cs) · [LabEngine.swift](../../desktop/macos/Sources/LabEngine.swift) · [lab_runner.py](../../desktop/lab_runner.py#L362) |

**共享代码的范围**　构建脚本将 [plugin/engine.js](../../plugin/engine.js) 复制到桌面运行目录。引擎提供图块、星点检测、曲线和光晕计算等函数。桌面特有的多滤镜、选星表、缓存、任务协议在 `desktop/` 下。独立 [UXP 插件](../../plugin/manifest.json) 另有自己的启动入口。桌面端通过生成的脚本调用 Photoshop。修改共享引擎会影响多个入口，修改 WPF 面板只改变 Windows 客户端。

## 2　入口决定处理路径

| 用户操作 | 输入和任务模式 | 下一步 | 可见结果 |
|---|---|---|---|
| 读有星原图和无星背景 | `pair`，两张对齐的图 | 逐通道求正差，保留负残差校正信息 | [星空三步](ui-guide.md#zone) |
| 读独立星点层和无星背景 | `stars`，两张对齐的图 | 使用已有星点，按输入选择加法或滤色关系 | [强化与柔焦](ui-guide.md#boost) |
| 直接打开单张照片 | `photo`，一张图 | `PhotoSession` 计算高光扩散与空间蒙版，跳过星表 | [通用柔焦](ui-guide.md#photo) |
| 打开 Lab | 单张 TIFF 或 Photoshop 来源 | 按勾选顺序执行反卷积、降噪、去星与分层。局部用于试参，整图分层可生成 `stars` 任务 | [Lab 双视图](ui-guide.md#lab) |
| 打开 `.msf` / `.starsoft` | 按工程内 `source.json` 恢复模式 | 校验快照和历史，创建新的工作目录，重算预览 | [历史面板](ui-guide.md#history) |

星空流程假定双图尺寸一致、配准一致、色彩配置匹配。尺寸正确无法保证星点在两张图中位置相同。若满屏出现双边或假星，先检查图层顺序、配准和混合关系。原始位深记录在元数据中，进入工作目录的 RGB 条带按每通道 16 位保存。8 位输入转换为 16 位容器不能恢复丢失的阶调。

## 3　星空处理管线

![星空双图经内存决策、原尺寸读入和星表建立后，按当前步骤生成缩星、强化、柔焦结果](diagrams/pipeline.svg)

[打开矢量图](diagrams/pipeline.svg)

[Session.render](../../desktop/worker.cjs#L1060) 用 `manual` 和 `step` 确定计算终点。快速调整会计算到第③步。精调选择第①步时只看缩星，选择第②步时包含缩星和强化，选择第③步时才包含柔焦。**需要三步结果时，导出前回到第③步并等待当前帧就绪。** 进入前一步检查不会删除后续配方。

| 子系统 | 输入 → 输出 | 主要模块 |
|---|---|---|
| 背景与检测 | 原尺寸源图条带 → 背景场、银河网格、候选星表、空间索引 | [measure](../../desktop/worker.cjs#L586) · [catalog](../../desktop/catalog.cjs) · [selection](../../desktop/selection.cjs) |
| 配方归一化 | 快速参数、详细参数、滤镜和子蒙版 → 有序且可验证的步骤 | [settings](../../desktop/worker.cjs#L351) · [filters](../../desktop/filters.cjs#L46) |
| ① 分区缩星 | 原始星点、银河分区、保护与局部范围 → 缩星后的星点层 | [曲线和缩星](../../desktop/worker.cjs#L713) · [区域蒙版](../../desktop/zone-masks.cjs) |
| ② 亮星强化 | 当前星点、选中的候选、强度和层参数 → 强化层及权重 | [强化配置](../../desktop/worker.cjs#L415) · [排名](../../desktop/ranked-stars.cjs) |
| ③ 光学柔焦 | 候选、层顺序、局部权重、光学参数 → 柔焦通道、合成结果 | [柔焦层循环](../../desktop/worker.cjs#L1268) · [微小候选](../../desktop/micro-stars.cjs) · [混合](../../desktop/optical-mix.cjs) |
| 显示与输出 | 同一配方 → 交互图、正式预览、原尺寸数据或分层清单 | [interactive](../../desktop/interactive.cjs) · [frame-cache](../../desktop/frame-cache.cjs) · [bands](../../desktop/bands.cjs) · [ps-plan](../../desktop/ps-plan.cjs) |

## 4　状态归属和生命周期

| 生命周期 | 数据 | 更新或失效方式 |
|---|---|---|
| 一次手势 | 当前拖动对象、选星变化、临时画面、待更新标记 | 手势结束使旧草稿失效。选星表必须与当前步骤和滤镜匹配 |
| 一个已显示帧 | 桌面端位图、帧号、视口与分屏状态 | 只接受当前编辑版本。增量图块还要匹配父帧 |
| 一个编辑会话 | 源像素或条带引用、参考星表、微小候选、缩星结果、光学计算计划 | 参数改变按依赖重算。切换源图重新建会话。跨会话可读匹配的星表缓存 |
| 同一数据目录 | 自动历史、预设、可再生成的星表缓存、Photoshop 回执 | 按用途分目录。只把星表视为可再生缓存，其他记录可能影响作品恢复 |
| 用户文件 | `.msf`（兼容 `.starsoft`）、TIFF、PSD/PSB | 工程含输入快照和配方。TIFF 是合成输出。PSD/PSB 中的组标记需配合同机回执才能尝试更新 |

举例说，用户只切换选中的滤镜时，`selected` 改变面板内容，`on` 和 `opacity` 仍决定该层能否贡献效果。[historyKey](../../desktop/filters.cjs#L96) 比较时会消除焦点差异，历史快照仍能保存焦点。用户真正改了强度才需要新的计算与历史比较。

## 5　两条独立的处理路径

### 通用柔焦

[PhotoSession](../../desktop/photo.cjs#L219) 用确定性的比例构建光场与预览，按滤镜顺序组合辉光、方向性光线等效果。它复用桌面端的滤镜、空间子蒙版、历史和导出入口。其 `pf*` 参数、采样比例和输出实现独立。导出阶段逐块读取源像素并复用 `photo-next.u16`，多层处理无需在内存中保留每层整张 RGB 图。详见 [photo.cjs 的导出逻辑](../../desktop/photo.cjs#L380)。

### Lab 单图预处理

桌面端写 `lab-source.json` 和每次运行的 `request.json`。Python 按有效矩形读源图，将已开启步骤按 `conv → noise → stars` 排序。中间帧可写入映射文件，模型按阶段运行。`result.json` 给出区域、阶段、设备和时间信息。局部结果只能用于预览。[进入精调](../../desktop/Lab.cs#L517) 需要整图和去星与分层，交接后建立独立的星空任务目录。

Lab 推理使用外部离线后端，Windows 可用 DirectML，macOS 代码支持 Core ML。星空渲染的 [gpu.cjs](../../desktop/gpu.cjs#L190) 则在 Windows 检查双精度 OpenCL，在 macOS 尝试[原生多核扩展](../../desktop/macos/accel/starsoft_accel.mm)。一个入口启用设备加速，不能据此推断其他步骤也在使用该设备。

## 6　跨平台修改入口

| 改动对象 | Windows | macOS | 共同约束 |
|---|---|---|---|
| 新建、复制和默认参数 | [Filters.cs](../../desktop/Filters.cs) · [Controls.cs](../../desktop/Controls.cs) | [FilterLayers.swift](../../desktop/macos/Sources/FilterLayers.swift) · [FilterPanel.swift](../../desktop/macos/Sources/FilterPanel.swift) | [filters.cjs](../../desktop/filters.cjs) 与构建生成的 `controls.json` |
| 拖动与选星 | [StarRange.cs](../../desktop/StarRange.cs) · [Viewport.cs](../../desktop/Viewport.cs) | [StarRange.swift](../../desktop/macos/Sources/StarRange.swift) · [ViewportView.swift](../../desktop/macos/Sources/ViewportView.swift) | 排名映射表、叠加标记和帧的格式 |
| 点线、蒙版和曲线 | [UPoint.cs](../../desktop/UPoint.cs) · [Curves.cs](../../desktop/Curves.cs) | [局部控制](../../desktop/macos/Sources/MainWindow+UPointAndSheets.swift) · [曲线](../../desktop/macos/Sources/CurveEditorView.swift) | 归一化坐标、局部范围和旧配方还原 |
| 工程与历史 | [Projects.cs](../../desktop/Projects.cs) | [ProjectZipIO.swift](../../desktop/macos/Sources/ProjectZipIO.swift) | [版本门槛与历史提交](contracts.md#project) |
| 构建与交付 | [build-desktop.ps1](../../desktop/build-desktop.ps1) | [build-macos.sh](../../desktop/macos/build-macos.sh) | 同步模块清单，重建脚本前导代码和参数表 |

[下一篇 · 渲染、内存和选星](rendering.md)
