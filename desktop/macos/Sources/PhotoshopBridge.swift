// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation
import AppKit

final class PhotoshopBridge {
    var photoshopAppURL: URL?

    init() {
        photoshopAppURL = AppPaths.findPhotoshopApp()
    }

    func runAction(
        jobDir: URL,
        action: String,
        isCancelled: @escaping () -> Bool,
        onStatus: @escaping (String) -> Void,
        onProgress: ((Int) -> Void)? = nil
    ) async throws -> [String: Any] {
        guard let psApp = photoshopAppURL, FileManager.default.fileExists(atPath: psApp.path) else {
            throw StarSoftError("未找到 Adobe Photoshop 应用，请先点击左上「文件 ▾ → 指定 Photoshop 路径」选择 Photoshop.app。")
        }
        guard let preambleURL = AppPaths.resolveAsset("ps-preamble.js") else {
            throw StarSoftError("缺少运行时组件 ps-preamble.js，请重新运行 macOS 构建脚本。")
        }
        guard let scriptURL = AppPaths.resolveAsset("photoshop.js") else {
            throw StarSoftError("缺少组件 photoshop.js。")
        }

        let fm = FileManager.default
        try fm.createDirectory(at: jobDir, withIntermediateDirectories: true)
        let linksDir = AppPaths.dataRoot.appendingPathComponent("ps-links-v1", isDirectory: true)
        try fm.createDirectory(at: linksDir, withIntermediateDirectories: true)

        let opId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let activeFile = jobDir.appendingPathComponent("active.txt")
        let replyFile = jobDir.appendingPathComponent("reply-\(opId).json")
        let progressFile = jobDir.appendingPathComponent("progress-\(opId).txt")
        let psjsFile = jobDir.appendingPathComponent("run-\(opId).psjs")

        try opId.write(to: activeFile, atomically: true, encoding: .utf8)

        let reqObj: [String: Any] = [
            "dir": jobDir.path,
            "links": linksDir.path,
            "id": opId,
            "action": action
        ]
        let reqJSON = String(data: try JSONSerialization.data(withJSONObject: reqObj), encoding: .utf8) ?? "{}"
        let preamble = try String(contentsOf: preambleURL, encoding: .utf8)
        let body = try String(contentsOf: scriptURL, encoding: .utf8)
        let fullScript = preamble + "\nconst DESKTOP_REQUEST=" + reqJSON + ";\n" + body + "\n"
        try fullScript.write(to: psjsFile, atomically: true, encoding: .utf8)

        DispatchQueue.main.async {
            onStatus(action == "new" ? "正在 Photoshop 中新建文档…" :
                action == "read" || action == "lab-read" || action == "photo-read" ? "正在向 Photoshop 请求读取当前文档图层…" : "正在向 Photoshop 写回分层结果…")
        }

        defer {
            if let cur = try? String(contentsOf: activeFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               cur == opId {
                try? "closed".write(to: activeFile, atomically: true, encoding: .utf8)
            }
            try? fm.removeItem(at: psjsFile)
            try? fm.removeItem(at: replyFile)
            try? fm.removeItem(at: progressFile)
        }

        if isCancelled() { throw CancellationError() }

        // Trigger Photoshop to run the .psjs script via macOS `open -a`
        let openProc = Process()
        openProc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        openProc.arguments = ["-a", psApp.path, psjsFile.path]
        try openProc.run()
        openProc.waitUntilExit()
        if openProc.terminationStatus != 0 {
            throw StarSoftError("无法向 Photoshop 发送脚本（open 返回 \(openProc.terminationStatus)）。")
        }

        let started = Date()
        var lastActivity = Date()
        var lastProgressText = ""
        var lastProgressMtime: Date? = nil
        var lastPercent = 0

        while true {
            if isCancelled() {
                try? "cancelled".write(to: activeFile, atomically: true, encoding: .utf8)
                throw CancellationError()
            }
            if fm.fileExists(atPath: progressFile.path) {
                if let attrs = try? fm.attributesOfItem(atPath: progressFile.path),
                   let mtime = attrs[.modificationDate] as? Date,
                   let txt = try? String(contentsOf: progressFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) {
                    if mtime != lastProgressMtime || txt != lastProgressText {
                        lastProgressMtime = mtime
                        lastProgressText = txt
                        lastActivity = Date()
                    }
                    if let pct = Int(txt), pct > lastPercent, pct <= 100 {
                        lastPercent = pct
                        DispatchQueue.main.async { onProgress?(pct) }
                    }
                }
            }
            if fm.fileExists(atPath: replyFile.path) {
                try await Task.sleep(nanoseconds: 60_000_000)
                if let rawData = try? Data(contentsOf: replyFile), !rawData.isEmpty,
                   let reply = (try? JSONSerialization.jsonObject(with: rawData)) as? [String: Any] {
                    let ok = (reply["ok"] as? NSNumber)?.boolValue ?? false
                    if !ok {
                        let msg = (reply["message"] as? String) ?? "Photoshop 返回未知错误。"
                        let safeGroup = (reply["safeGroup"] as? NSNumber)?.boolValue ?? false
                        if action == "update" && safeGroup {
                            throw ReeditError(msg)
                        }
                        throw StarSoftError(msg)
                    }
                    return (reply["result"] as? [String: Any]) ?? [:]
                }
            }
            if Date().timeIntervalSince(lastActivity) > 300 {
                throw StarSoftError("等待 Photoshop 响应超时（超过 5 分钟无进展）。请确认 Photoshop 未弹出阻塞对话框。")
            }
            if Date().timeIntervalSince(started) > 1800 {
                throw StarSoftError("Photoshop 传输总耗时超过 30 分钟上限，已停止等待。")
            }
            try await Task.sleep(nanoseconds: 120_000_000)
        }
    }
}
