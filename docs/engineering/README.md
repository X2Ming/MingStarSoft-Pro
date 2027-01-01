<!-- SPDX-License-Identifier: LicenseRef-MITNC-1.0 -->
<!-- Copyright (c) 2026 X_ming · github.com/X2Ming -->

# MingStarSoft (MSF) Desktop 工程指南

**0.9.1 U4 Photo R1.1**　·　`beta-photo-r1`　·　[开发交接](../../HANDOFF.md)　·　[界面图册](ui-guide.md)　·　[源码根目录](../../)

在「③ 光学柔焦」里拖动选星范围，会同时牵动窗口标记、后台渲染和工程历史。读懂这条路径，便能判断改动该放在哪个模块，以及怎样验证它没有改变最终输出。

[![窗口、工作进程、Lab 与 Photoshop 的运行关系](diagrams/runtime.svg)](diagrams/runtime.svg)

## 从任务进入

| 想解决的问题 | 先读 | 继续查看 |
|---|---|---|
| Windows 和 Mac 各自管什么，哪些算法共用？ | [系统架构与模块职责](architecture.md) | [运行架构图](diagrams/runtime.svg) |
| 细星层处理了哪些星？局部控制点怎样影响它？ | [渲染、内存和选星](rendering.md) | [星空数据流图](diagrams/pipeline.svg) · [柔焦镜实图](ui-guide.md#soft) |
| 拖动时显示哪一帧？大图何时读取原始像素？ | [预览时序](rendering.md#preview) | [时序图](diagrams/preview.svg) · [内存和磁盘](rendering.md#memory) |
| 怎样读写工程并在 PS 中继续编辑？ | [进程协议、工程格式与 Photoshop 写回](contracts.md) | [工程与历史](contracts.md#project) |
| 怎样构建、修改和提交？ | [软件工程范式与开发流程](development.md) | [验收矩阵与故障定位](verification.md) |
| 怎样核对新版界面和交互？ | [界面图册与交互验收](ui-guide.md) | [连续放置](ui-guide.md#local) · [Lab 分层](ui-guide.md#lab) · [通用柔焦](ui-guide.md#photo) |

## 从实际界面进入

[![银拱样例，细星轻柔叠加到普通光学柔焦](ui/gentle-layer.png)](ui-guide.md#soft)

图册含 16 张 Windows 实际窗口截图和 1 张[滤镜列表近图](ui-guide.md#filters)。打开对应章节可以对照参数、处理结果、操作步骤和源码。macOS 的实现说明来自代码检查，仍需在 Mac 上编译验证。测试输入、原始工程和模型权重均不随图册提交。

本手册跟踪私有 Photo 分支。`8a48380` 是 U4 Photo 基线，`fccad10` 引入细星轻柔，`dd2c102` 合并新建柔焦镜入口并保留旧工程。R1.1 UI 仅更新滤镜列表排布，窗口版本号沿用 R1.1。其他分支的预览策略和早期实验记录仅作历史参考。

维护者　[X_ming](https://github.com/X2Ming) · [许可](../../LICENSE)
