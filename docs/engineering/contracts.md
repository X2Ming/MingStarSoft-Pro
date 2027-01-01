<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X_ming · github.com/X2Ming -->

# 进程协议、工程格式与 Photoshop 写回

[工程文档首页](README.md) · [运行架构](architecture.md) · [开发与变更](development.md)

本章记录桌面端内部契约。各版本以随程序构建的工作进程和脚本为准，外部工具不要直接覆写运行中的任务目录。

## 1　窗口与工作进程

[Windows WorkerHost](../../desktop/MingStarSoftDesktop.cs#L687) 和 [Mac WorkerHost](../../desktop/macos/Sources/WorkerHost.swift#L14) 启动 `node worker.cjs <任务目录>`。每行是一个 UTF-8 JSON 对象。标准输入发请求，标准输出读消息，诊断信息放标准错误。两端只允许一个未完成请求。`progress` 可出现多次，`error` 包含 `message`，其他完成消息结束当前请求。不要往标准输出插入调试日志。

| 请求 `cmd` | 成功响应 `kind` | 前提或副作用 |
|---|---|---|
| `render` | `ready` | 首次打开会话，归一化参数，准备预览、帧号和历史候选。`restore` 可恢复活动记录 |
| `draft` | `draft` | 需要已有结果，按 `rect=[x,y,w,h]` 生成拖动草稿 |
| `liveMask` / `liveHits` | `liveMask` / `liveHits` | 获取黑白权重或局部命中。独立于原尺寸导出 |
| `liveCurve` / `liveSoft` | `live` | 专用局部计算命令。Windows 常规参数拖动用 `draft` |
| `inspect` | `native` | 用当前配方重算限定原尺寸矩形。`compare` 请求参考画面 |
| `accept` | `accepted` | 提交待记录快照，返回 `persistent` 表示外部自动历史是否写成功 |
| `preset` | `preset` | `op` 为 `list`、`save`、`apply`、`delete`，可返回确认需求 |
| `tiff` / `ps` | `tiff` / `ps` | 要求已有当前结果。写出原尺寸像素或分层数据，仍需客户端或宿主完成文件写入 |

[完整分派](../../desktop/worker.cjs#L1627) · [窗口请求参数](../../desktop/MingStarSoftDesktop.cs#L2130) · [输出准备与取消](../../desktop/PhotoshopEdit.cs#L49)

下面是配对任务已备好源文件时的请求示例。每行在上一条完成后发送。正式客户端在发送第二行之前还会检查编辑版本和读取显示数据。

```jsonl
{"cmd":"render","restore":false,"settings":{"manual":true,"step":3,"shrink":50,"boost":50,"soft":50,"range":112,"sat":100,"detail":{},"picker":true,"rangeGuide":true,"deferHistory":true}}
{"cmd":"accept"}
```

`ready.frame` 是工作进程的帧编号。`patch.parent` 必须等于当前显示帧，且位图尺寸一致，窗口才能读取补丁。`_revision` 是 Windows 窗口判断编辑是否过期的本地编号。两者用途不同。测试直接调用 `Session.render` 且未设 `deferHistory` 时，工作进程会直接提交历史。

## 2　任务目录与二进制数据

| 文件 | 写入和消费 | 约定 |
|---|---|---|
| `source.json`、可选 `icc.bin` | 桌面文件入口、PS 或 Lab → 工作进程 | 尺寸、模式、位深、配置名称和源描述，ICC 独立存放 |
| `in-<y>.bin`，双图另有 `bg-<y>.bin` | 读入端 → 算法及工程封装 | `y` 为从 0 开始的首行坐标，间隔 256。RGB 交错、每通道 16 位，长度 `6 × w × min(256,h−y)` 字节 |
| `before.rgb`、`after.rgb`、`preBoost.rgb`、`preSoft.rgb` | 工作进程 → 显示端 | RGB8，无图像头，需匹配实际预览宽高。步骤对照图按需生成 |
| `patch.rgb`、`live.rgb`、`live-mask.gray` | 工作进程 → 局部更新 | 补丁或草稿只覆盖指定区域。灰度每像素一字节 |
| `inspect.rgb`、`reference.rgb`、可选 `inspect.u16` | 原像素核查 → 对比显示或测试 | 参考图取决于 `compare`，原始 16 位数据取决于 `raw` |
| `stars.idx`、`small.idx`、`hits.bin` | 工作进程 → 局部拾取和命中提示 | 按需写入，微小候选索引首次补扫后产生 |
| `range-guide.bin` | [Catalog.guide](../../desktop/ranked-stars.cjs#L292) → [RangeGuide](../../desktop/StarRange.cs#L27) | 前 10,001 项为每 0.01% 对应的数量。随后每候选五项 Float32，依次是 x、y、半径、分箱与资格位、打包 RGB。共 `4 × (10001 + 5 × total)` 字节 |
| `range.bin` | [Catalog.overlay](../../desktop/ranked-stars.cjs#L309) → 选星覆盖图 | 每记录五项 Float32。第四项为新增、保留或移除标志。该文件不能当作完整的候选表 |
| `composite.u16` | 工作进程 → TIFF 写入器 | 原尺寸 RGB16 像素。最终 TIFF 另含文件头和图像属性 |
| `output.json` 与各输出平面 | 工作进程 → Photoshop | 包含合成、缩星、强化、柔焦和可选重编辑计划 |

[工作目录输入校验](../../desktop/worker.cjs#L470) · [预览色彩转换](../../desktop/Projects.cs#L368) · [局部补丁](../../desktop/frame-cache.cjs#L180)

<a id="project"></a>
## 3　工程、自动历史和预设

`.msf`（向下兼容旧版 `.starsoft`）是 ZIP 容器。Windows [ProjectIO](../../desktop/Projects.cs#L240) 只提取已知条目，按图像尺寸检查每条带长度。`source.json` 读取上限 64 KiB，`history.json` 和可选 `icc.bin` 各为 16 MiB。元数据的位深为 8 或 16，边长至多 65,535，总像素至多 320,000,000。以上是输入校验值，不代表大图验收结果。

```text
工程
├── source.json                         输入身份、尺寸、模式
├── icc.bin                             有内嵌配置时保存
├── in-0.bin, in-256.bin, …             所有模式
├── bg-0.bin, bg-256.bin, …             pair / stars
└── history.json
    ├── version, source, active
    └── entries[]                       at, parent, settings
        └── settings.filters[]          使用滤镜栈时
            ├── step, id, name, selected, on, opacity, detail
            ├── inCurve, outCurve       第①步按需
            └── masks[]                 子蒙版或旧局部配方
```

- [滤镜校验](../../desktop/filters.cjs#L46) 要求 ID 唯一，一个步骤至多选中一个滤镜。没有选中项时选首项。`selected` 控制编辑焦点，`on` 与 `opacity` 控制贡献。滤镜栈存在时，该层的曲线与蒙版以层内记录为准。
- [曲线点](../../desktop/worker.cjs#L60) 为 0–255 的整数坐标，横坐标严格递增，最多 16 点。只有恒等端点的曲线可归一化为空。区分空曲线和当前模式。
- [历史提交](../../desktop/worker.cjs#L1546) 先写任务目录，再尝试写自动历史。回到已有快照后继续编辑，新增项的 `parent` 指向当时活动项。`persistent=false` 时应提示另存工程，避免依赖下次自动恢复。

| 存储对象 | 可读版本和写入规则 |
|---|---|
| 星空与照片工程历史 | [schema](../../desktop/worker.cjs#L12) 识别 v1–v5 和 v7。旧基础配方、早期局部、扩展蒙版、多层、排名与 `opticalKnee` 物理柔拐点分别需要不同版本（启用 `opticalKnee` 写 v5，缺省时按旧模型原样回读）。任一历史项使用细星补选字段，整份历史升为 v7 |
| 个人预设 | [presets.cjs](../../desktop/presets.cjs#L104) 接受 v1、v2、v3、v5。包含全局细星设置的预设为 v5，包含 `opticalKnee` / `shoulderFit` / 排名选星的全局预设为 v3。仅局部时另按保存内容决定版本 |
| 兼容模型 | `model=0/1` 分别表示旧经典柔焦和 PSF 星晕。打开、复制、另存保留原值。新建普通柔焦与细星轻柔用 `model=2` |
| HD+ | [needsHD](../../desktop/worker.cjs#L343) 拒绝该分支不能还原的全局缩星等参数。主编辑入口也会拒绝带 `transparent` 或非空 `masked` 标记的工程。保留原件，用对应客户端打开 |

**恢复顺序**　[Session.load](../../desktop/worker.cjs#L495) 以源内容计算身份。普通任务、已保存工程、PS 回执使用不同的历史文件名。先检查同一身份的 `history-photo-r1`，缺失时尝试旧 `history-v1`，旧文件不兼容可跳过，再读取工程内历史。当前历史文件损坏会报错。已核验的 Photoshop 回执可把活动配方切回宿主实际版本。程序不会把新历史写回旧目录。

**预设迁移**　`global`、`local`、`both` 分别承载全局、局部、两者。跨图应用带位置的预设需要确认，迁移后的区域停用并清理原取样和手选身份。应用或删除时核对 `revision`，防止覆盖列表打开后的变化。详见 [applyPreset](../../desktop/presets.cjs#L74)。

## 4　Photoshop 写回与重编辑

桌面端在任务目录写 `active.txt` 和 `run-<id>.psjs`，后者由构建得到的前导脚本、任务参数和 [photoshop.js](../../desktop/photoshop.js#L75) 组成。通过 `progress-<id>.txt`、`reply-<id>.json` 识别本次操作。工作进程返回 `kind=ps` 只说明输出数据准备完毕。宿主回复成功才表示已写入。

| 情况 | Photoshop 中可看到什么 | 实现 |
|---|---|---|
| 单个缩星计算通道 | 内外星层、银河蒙版与剪贴曲线。直接自定义模式的曲线可以位于基础曲线计划中，旧叠加可另建自定义曲线 | [曲线输入](../../desktop/worker.cjs#L425) · [宿主建层](../../desktop/photoshop.js#L679) |
| 多个缩星计算通道 | `shrinks` 列出参与的缩星像素层和范围蒙版，`plan` 和 `userCurves` 置空。此路径没有每一层的 PS 原生可编辑曲线 | [输出清单](../../desktop/worker.cjs#L1614) · [宿主分支](../../desktop/photoshop.js#L669) |
| 强化和柔焦 | 强化按叠层数、混合方式、透明度与蒙版建组。柔焦按输出描述建层 | [组装](../../desktop/photoshop.js#L705) |
| 本地工程导出 | 右上角调用 `new`，自动新建 16 位文档。星野工程写入分层结果，普通照片写入一张合成结果层。原有 PS 文档保持不变 | [入口条件](../../desktop/PhotoshopEdit.cs#L21) · [宿主建层](../../desktop/photoshop.js#L594) |

**更新柔焦**　组标记和本地 `ps-links-v1` 回执共同定位文档。读取时检查 `ps-return.json` 和源图身份，更新时再核对 `ps-link.json`、组 ID、版本、底层配方和受管图层。手修、锁定、撤销或结构变化可能导致更新被拒绝。重新读取或新建结果组，避免覆盖手工修改。[更新检查](../../desktop/photoshop.js#L321) 与 [增量输出优化](../../desktop/ps-plan.cjs#L35) 是两层判断。无法复用旧条带时可以准备完整计划，仍需通过宿主检查。

**失败与取消**　[准备输出](../../desktop/PhotoshopEdit.cs#L49) 时使用独立的取消标记，工作进程在检查点停止。宿主按操作 ID 检查任务是否有效，利用 `suspendHistory / resumeHistory` 提交或回滚。失败的新文档关闭且不保存。测试这些行为使用临时文档。

[下一篇 · 工程范式和开发流程](development.md)
