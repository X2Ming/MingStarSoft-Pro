<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X_ming · github.com/X2Ming -->

# 软件工程范式、设计决策与开发流程

[工程文档首页](README.md) · [系统架构](architecture.md) · [验证和交付](verification.md)

## 1　实际采用的开发方式

| 工程方式 | 在代码中如何体现 | 修改时先看哪里 |
|---|---|---|
| 事件驱动的原生客户端 | WPF 用 `partial class MainWindow` 把窗口拆到多个文件，AppKit 用控制器和扩展分工。回调更新参数、触发请求，再刷新画布 | [Controls.cs](../../desktop/Controls.cs) · [MainWindowController.swift](../../desktop/macos/Sources/MainWindowController.swift) |
| 进程隔离 | 窗口拥有编辑版本和输入状态，独立 Node 会话拥有计算状态，Lab 另启 Python。同步点是消息与文件 | [WorkerHost](../../desktop/MingStarSoftDesktop.cs#L678) · [协议表](contracts.md) |
| 按步骤组织的图像处理 | 配方按步骤排列，各层各有参数、显隐、不透明度和局部区域。上游结果成为后续输入 | [filters.stage](../../desktop/filters.cjs#L87) · [Session.render](../../desktop/worker.cjs#L1060) |
| 数据驱动与函数计算 | 参数表提供范围和默认值。排名、曲线、局部权重可以用合成输入单测。热路径使用定长数组和条带 | [控制表](../../desktop/worker.cjs#L192) · [ranked-stars](../../desktop/ranked-stars.cjs) · [bands](../../desktop/bands.cjs) |
| 快照和版本迁移 | 保存可重放的配方与源像素。历史项保留父项。额外能力按内容提高版本要求 | [schema](../../desktop/worker.cjs#L12) · [ProjectIO](../../desktop/Projects.cs#L240) |
| 分层验证 | 先用算法断言，再跑工作进程和窗口手势。与 Photoshop 或硬件相关的结论另列证据 | [测试矩阵](verification.md) |

Windows 多个 `partial` 文件共享一个对象和私有状态。排查 UI 错误时，先循「输入事件 → 当前参数 → 提交快照 → 返回值 → 控件刷新」定位。不要假设每个文件单独持有一个视图模型。跨平台业务规则放在共享模块，两端负责各自的控件布局、焦点、快捷键和进程交互。

## 2　关键设计决策

以下记录从现行代码和回归用例整理，编号用于文档内引用。

| 编号 | 约束与选择 | 代价和验证方式 |
|---|---|---|
| ADR-01 | 两个原生客户端调用同一工作进程协议，共享选星和合成实现 | 客户端仍分别维护手势和文件读写。任何字段变化都要核对两端、构建清单和输出 |
| ADR-02 | 以原始星表稳定排名，普通层独立选择。细星轻柔额外扫描微小候选，默认补足前层 | 首次补扫有成本。检查普通 → 细星 → 普通的第三层能否再次命中 |
| ADR-03 | 手势期间可显示近似图，选星标记在本地更新。正式结果按版本确认 | 视图有分辨率和时序差异。分别检查标记响应、正式帧、历史及原尺寸输出 |
| ADR-04 | 依据像素数和内存预算决定常驻或条带处理。工作文件承载大块像素 | 节省内存会增加磁盘读写。测试两条路径的 16 位结果及空间不足处理 |
| ADR-05 | 只保留一个新建柔焦镜入口，保留历史光学模型及旧参数的解释 | 打开旧项目、复制旧层、另存和新建层应分别回归。仅隐藏旧入口不能删除旧解析器 |
| ADR-06 | 更新已有 Photoshop 结果组依赖来源与受管层回执 | 找不到有效回执时允许另建结果组。保留手修内容优先，不能按图层名猜测更新目标 |

## 3　从源码构建

在独立检出目录中操作。构建会刷新生成文件。先检查 `git status --short`，避免把本地素材、生成的发布包或其他人的变更带入提交。下列命令从仓库根目录执行。

### Windows x64

准备 Windows PowerShell、.NET Framework 4.8 和 Node.js。打包时 [脚本](../../desktop/build-desktop.ps1#L47) 按 `node --version` 寻找对应许可文件。当前仓库配有 [Node v24.16.0 声明](../../desktop/notices/node-v24.16.0-LICENSE.txt)。

```powershell
node --version
node scripts/build.cjs --standalone-only
powershell.exe -NoProfile -ExecutionPolicy Bypass -File desktop/build-desktop.ps1 -BundleNode
```

1. [scripts/build.cjs](../../scripts/build.cjs) 生成 `MingStarSoft.psjs`。桌面脚本从中提取 `ps-preamble.js`。
2. [build-desktop.ps1](../../desktop/build-desktop.ps1) 复制引擎和运行模块，生成 `controls.json`，调用框架的 x64 编译器。`-BundleNode` 把 Node 及匹配许可带入 `desktop/dist/`。
3. 运行 `desktop/dist/MingStarSoftDesktop.exe`，核对标题和界面。需要离线 Lab 时按[安装检查](../../desktop/Lab.cs#L121)准备合法可用的后端。原始模型和推理运行环境不随本仓库分发。

### macOS

准备 macOS 13 或更新版本、Xcode 命令行工具、匹配架构的 Node。构建会更新 `desktop/dist-macos` 和兼容用的 `desktop/dist`，请与 Windows 产物分开。可选原生扩展还需要 Node 头文件。

```sh
node scripts/build.cjs --standalone-only
bash desktop/macos/build-macos.sh --bundle-node
open desktop/dist-macos/MingStarSoftDesktop.app
```

在 Mac 上用 `bash desktop/macos/Tests/run-macos-tests.sh` 跑[平台套件](../../desktop/macos/Tests/run-macos-tests.sh)，记录 SDK、芯片、运行时和跳过项目。[Mac 开发说明](../../desktop/macos/开发说明.md)列出 Lab 依赖和打包限制。Windows 上的 Swift 语法检查不覆盖 AppKit 链接、启动或宿主交互。

## 4　一次变更应如何落地

### 示例 A　增加一个可保存的柔焦参数

1. 写出旧工程缺少字段时的值，明确参数随滤镜、独立局部配方或整个工程保存。检查 [worker 参数表](../../desktop/worker.cjs#L192)、[分步键](../../desktop/filters.cjs) 和 [排名参数](../../desktop/ranked-stars.cjs#L10)。
2. 把值接到真正使用它的计算函数，检查参数是否改变选择条件、光学轮廓或合成。同步更新有关的缓存键、交互路径、原尺寸导出和可选设备路径。
3. 分别检查新建、复制、旧配方、预设迁移、历史恢复。旧程序无法安全解释时，更新历史、预设和两端读取版本判断并给出明确错误。
4. 两端更新参数界面，重建 `controls.json`。验证关闭该项可以回到既有行为，常驻与条带路径在同一输入下符合预期。

### 示例 B　只改滤镜列表布局

保留滤镜 ID、顺序、焦点、开关、透明度、菜单和子蒙版关系。直接点开关只切换该层，点行主体只切换焦点。对长名称、禁用层、多个局部点、窄侧栏和键盘操作分别检查。更新[图册](ui-guide.md)和对应窗口用例。没有新参数语义时无需提高文件版本。

### 审查与交付清单

- [ ] 说明涉及的需求编号、触发步骤、修改范围和可撤销方式。
- [ ] 写出输入、输出、缓存失效点及失败处理。涉及宿主更新时说明如何保留用户图层。
- [ ] 保存旧版输入或合成样例的预期结果，分别写明实际通过、未运行和平台限制。
- [ ] 修改共享模块时检查两个构建脚本。更新当前版截图、技术文档与 [HANDOFF](../../HANDOFF.md)。
- [ ] 执行 `git diff --cached --check` 并检查暂存清单。只提交本次文件。检查截图中是否出现私人路径、素材来源信息、通知或个人账号。
- [ ] 核对交付分支和仓库可见性。功能变更与纯文档可分开提交。回退选择对应提交或上一份独立构建，保留原工程备份。

[下一篇 · 需求追踪、测试与问题定位](verification.md)
