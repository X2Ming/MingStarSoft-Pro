// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    var mainController: MainWindowController?
    private var pendingFiles: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        if let icon = Theme.loadBrandIcon() {
            NSApp.applicationIconImage = icon
        }
        buildMainMenu()

        let ctrl = MainWindowController()
        self.mainController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let args = Array(CommandLine.arguments.dropFirst())
        if !args.isEmpty {
            ctrl.handleStartupArgs(args)
        } else if !pendingFiles.isEmpty {
            let files = pendingFiles
            pendingFiles.removeAll()
            ctrl.handleOpenFiles(files)
        } else {
            ctrl.handleStartupArgs([])
        }
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        if let ctrl = mainController {
            ctrl.handleOpenFiles(filenames)
        } else {
            pendingFiles.append(contentsOf: filenames)
        }
        sender.reply(toOpenOrPrint: .success)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 MingStarSoft Desktop", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 MingStarSoft Desktop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // File Menu
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let labItem = NSMenuItem(title: "打开 Lab（单张原图预处理）", action: #selector(menuOpenLab), keyEquivalent: "l")
        labItem.target = self
        fileMenu.addItem(labItem)
        let psRead = NSMenuItem(title: "从 Photoshop 读取当前文档", action: #selector(menuReadPs), keyEquivalent: "r")
        psRead.target = self
        fileMenu.addItem(psRead)
        let openTiff = NSMenuItem(title: "打开双 TIFF…", action: #selector(menuOpenTiff), keyEquivalent: "o")
        openTiff.target = self
        fileMenu.addItem(openTiff)
        let openProj = NSMenuItem(title: "打开 .msf 工程…", action: #selector(menuOpenProject), keyEquivalent: "")
        openProj.target = self
        fileMenu.addItem(openProj)
        let saveProj = NSMenuItem(title: "保存 .msf 工程…", action: #selector(menuSaveProject), keyEquivalent: "s")
        saveProj.target = self
        fileMenu.addItem(saveProj)
        fileMenu.addItem(.separator())
        let exportTiff = NSMenuItem(title: "导出 16 位成片 TIFF…", action: #selector(menuExportTiff), keyEquivalent: "e")
        exportTiff.target = self
        fileMenu.addItem(exportTiff)
        let returnPs = NSMenuItem(title: "发送到 Photoshop", action: #selector(menuReturnPs), keyEquivalent: "")
        returnPs.target = self
        fileMenu.addItem(returnPs)
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // Edit Menu
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        let undo = NSMenuItem(title: "撤销", action: #selector(menuUndo), keyEquivalent: "z")
        undo.target = self
        editMenu.addItem(undo)
        let redo = NSMenuItem(title: "重做", action: #selector(menuRedo), keyEquivalent: "Z")
        redo.target = self
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window Menu
        let winItem = NSMenuItem()
        let winMenu = NSMenu(title: "窗口")
        winMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = winMenu
        mainMenu.addItem(winItem)
        NSApp.windowsMenu = winMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func menuOpenLab() { mainController?.showLab(inputPath: nil, fromPs: false) }
    @objc private func menuReadPs() { mainController?.beginReadFromPhotoshop() }
    @objc private func menuOpenTiff() { mainController?.promptOpenTiffPair() }
    @objc private func menuOpenProject() { mainController?.openProjectDialog() }
    @objc private func menuSaveProject() { mainController?.beginSaveProject() }
    @objc private func menuExportTiff() { mainController?.beginExportTiff() }
    @objc private func menuReturnPs() { mainController?.sendToPhotoshop() }
    @objc private func menuUndo() { mainController?.browseHistory(redo: false) }
    @objc private func menuRedo() { mainController?.browseHistory(redo: true) }
}

// Entry Point
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
