# MingStarSoft Pro

为银河、星座和深空照片调整星点。压低密集的小星，突出主星，再为亮星加一层柔和的光晕。可以独立处理 TIFF，也可以把调整结果分层送回 Photoshop。

**[下载 Windows 版](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/v0.9.1-beta.2/MingStarSoft-Pro-0.9.1-beta.2-Windows-x64.zip)　·　[下载 Mac 版](https://github.com/X2Ming/MingStarSoft-Pro/releases/download/v0.9.1-beta.2/MingStarSoft-Pro-0.9.1-beta.2-macOS-arm64.zip)**

桌面版 0.9.1 Beta 2　·　[安装](#install)　·　[三步上手](#start)　·　[Photoshop 插件](#uxp)　·　[常见问题](#faq)

[![银拱原图、Photoshop 插件和桌面版成片对比](docs/arch-pro/arch-compare.png)](docs/arch-pro/arch-compare.png)

[查看银拱原图](docs/arch-pro/raw.png) · [查看桌面版成片](docs/arch-pro/desktop.png) · [更多实拍对比和局部调整教程](docs/guide.md)

<a id="install"></a>
## 下载后怎么打开

| 电脑 | 安装方法 |
| --- | --- |
| Windows 10 / 11，64 位 | 完整解压到新文件夹，双击「启动MingStarSoftDesktop.cmd」。 |
| Mac，Apple 芯片，macOS 13 及以上 | 解压后把 MingStarSoftDesktop.app 拖进「应用程序」，从那里打开。 |

Mac 测试版尚未通过 Apple 公证。如果系统提示无法验证开发者，请先核对下载来源，再到「系统设置 → 隐私与安全性」查看打开选项。Intel Mac 暂无预编译包。

<a id="lab"></a>
### 按手里的素材选择入口

- **只有一张有星原图**　打开 Lab，点击「自动下载并安装」。首次安装需要联网，Mac 需先准备 [Python 3](https://www.python.org/downloads/macos/)（建议 3.12）。打开原图，先预览局部，确认去星效果后处理全图，点击「进入精调」。
- **已有原图和去星图**　选择「文件 → 打开双 TIFF」，载入两张已对齐的照片。可直接精调，无需安装 AI 组件。
- **正在用 Photoshop**　选中去星背景上方的黑底星点层，在桌面版选择「文件 → 从 Photoshop 读取当前文档」。Windows 用户也可运行「一键安装到Photoshop菜单.cmd」，重启 Photoshop 后从「滤镜 → MingStarSoft」打开。

<a id="start"></a>
## 三步调整星点

1. **分区缩星**　先减弱密集的小星。如果银核附近细节变少，降低银河内的缩星力度。
2. **亮星强化**　让星座轮廓更清楚。主星已经够亮时可以跳过。
3. **光学柔焦**　从柔焦镜 1 号开始。想保护地景或只调整一颗星，可用 U Point 控制点限定范围。

[![桌面版星点调整工作区](docs/arch-pro/workspace.png)](docs/arch-pro/workspace.png)

保存为 **.msf 工程**，以后可以接着调。完成后导出 16 位 TIFF，或选择「分层导出到 PS」新建分层文档。旧版 .starsoft 工程也能打开。

<a id="uxp"></a>
## Photoshop 插件 0.8.9

想全程在 Photoshop 里操作，可安装插件。需要 Photoshop 25.0 或更高版本，并提前准备分离好的星点和背景。需要 AI 去星时请用[桌面版 Lab](#lab)。

| 安装包 | 适用方式 |
| :--- | :--- |
| [Windows 一键安装包（ZIP）](StarSoft-0.8.9-Windows.zip) | 完整解压后双击 `一键安装到Photoshop.bat`，重启 Photoshop（[详细教程](installer/安装教程.md)） |
| [macOS 插件包（ZIP）](StarSoft-0.8.9-macOS.zip) | 将 `com.xming.starsoft.local` 复制到 Photoshop 的 `Plug-ins` 目录，`Cmd + Q` 完全退出后重启（[详细教程](installer/安装与使用说明-macOS.md)） |
| [Creative Cloud 安装包（CCX）](StarSoft-0.8.9.ccx) | 双击通过 Adobe Creative Cloud 安装（Win / macOS 通用） |
| [免安装单文件脚本（PSJS）](MingStarSoft.psjs) | 在 Photoshop 选择 **文件 → 脚本 → 浏览** 直接运行 |

安装后重启 Photoshop，在「增效工具 → StarSoft 星点柔焦」中打开。[查看插件操作步骤](docs/guide.md#uxp)

<a id="faq"></a>
## 常见问题

**Mac 版安装 AI 组件失败怎么办？** 先安装 Python 3.12，再重启应用并联网重试。选择本地 ZIP 时请使用[官方 InDe-1.0.3-local-windows-x64.zip 组件包](https://github.com/Indigo2233/InDe-Suite/releases/tag/v1.0.3-local)。Mac 版从中提取模型，首次配置依赖仍可能需要联网。

**为什么只有主星出现了光晕？** 先扩大选星范围，再提高「中暗星响应」。想保留细星的清晰度，可以单独调节「细星轻柔」。

**Windows 找不到 Photoshop 菜单怎么办？** 先启动目标版本的 Photoshop，关闭桌面版，再运行菜单安装脚本。成功后重启 Photoshop。

[反馈问题](https://github.com/X2Ming/MingStarSoft-Pro/issues)时，请附系统版本、操作步骤和错误提示。

[版本下载与更新说明](https://github.com/X2Ming/MingStarSoft-Pro/releases) · [工程文档](docs/engineering/README.md) · [许可协议 MITNC-1.0](LICENSE)

© 2026 X2Ming
