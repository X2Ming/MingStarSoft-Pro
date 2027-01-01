// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation
import AppKit

enum AppPaths {
    static let baseDir: URL = {
        if let res = Bundle.main.resourceURL {
            let runtime = res.appendingPathComponent("runtime", isDirectory: true)
            if FileManager.default.fileExists(atPath: runtime.path) { return runtime }
            return res
        }
        return URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    }()

    static var dataRoot: URL = resolveDataRoot()

    static func resolveDataRoot() -> URL {
        if let env = ProcessInfo.processInfo.environment["STARSOFT_DATA_ROOT"],
           !env.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           env.hasPrefix("/") {
            return URL(fileURLWithPath: env, isDirectory: true).standardizedFileURL
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        let modern = appSupport
            .appendingPathComponent("MingStarSoftDesktop", isDirectory: true)
            .appendingPathComponent("0.9.1-Lab-U4", isDirectory: true)
        migrateLegacyDataIfNeeded(appSupport: appSupport, modern: modern)
        return modern
    }

    private static func migrateLegacyDataIfNeeded(appSupport: URL, modern: URL) {
        let fm = FileManager.default
        let marker = modern.appendingPathComponent(".migrated-from-starsoft")
        if fm.fileExists(atPath: marker.path) { return }
        let legacy = appSupport
            .appendingPathComponent("StarSoftDesktop", isDirectory: true)
            .appendingPathComponent("0.9.1-Lab-U4", isDirectory: true)
        guard fm.fileExists(atPath: legacy.path) else { return }
        try? fm.createDirectory(at: modern, withIntermediateDirectories: true)
        for name in ["workspace-v3.json", "photoshop.txt", "scratch.txt", "low-memory.flag"] {
            copyIfMissing(from: legacy.appendingPathComponent(name), to: modern.appendingPathComponent(name))
        }
        for sub in ["history-photo-r1", "history-v1", "presets-v1", "ps-links-v1", "catalog-v1"] {
            copyDirMissing(from: legacy.appendingPathComponent(sub, isDirectory: true), to: modern.appendingPathComponent(sub, isDirectory: true))
        }
        try? "migrated".write(to: marker, atomically: true, encoding: .utf8)
    }

    private static func copyIfMissing(from src: URL, to dst: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) else { return }
        try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: src, to: dst)
    }

    private static func copyDirMissing(from srcDir: URL, to dstDir: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: srcDir.path) else { return }
        try? fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        guard let items = try? fm.contentsOfDirectory(at: srcDir, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        for item in items {
            let dst = dstDir.appendingPathComponent(item.lastPathComponent)
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir { copyDirMissing(from: item, to: dst) }
            else { copyIfMissing(from: item, to: dst) }
        }
    }

    static var jobsRoot: URL = resolveJobsRoot()

    static var preferLowMemory: Bool {
        get {
            if ProcessInfo.processInfo.environment["STARSOFT_LOW_MEMORY"] == "1" { return true }
            return FileManager.default.fileExists(atPath: dataRoot.appendingPathComponent("low-memory.flag").path)
        }
        set {
            let flag = dataRoot.appendingPathComponent("low-memory.flag")
            try? FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
            if newValue {
                try? "1".write(to: flag, atomically: true, encoding: .utf8)
            } else {
                try? FileManager.default.removeItem(at: flag)
            }
        }
    }

    static var catalogRoot: URL { dataRoot.appendingPathComponent("catalog-v1", isDirectory: true) }
    static var psPathFile: URL { dataRoot.appendingPathComponent("photoshop.txt") }
    static var workspaceFile: URL { dataRoot.appendingPathComponent("workspace-v3.json") }
    static var scratchConfigFile: URL { dataRoot.appendingPathComponent("scratch.txt") }

    static func resolveJobsRoot() -> URL {
        let local = dataRoot.appendingPathComponent("jobs", isDirectory: true)
        var root = ProcessInfo.processInfo.environment["STARSOFT_SCRATCH"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if root.isEmpty, let txt = try? String(contentsOf: scratchConfigFile, encoding: .utf8) {
            root = txt.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !root.isEmpty && root.hasPrefix("/") {
            return URL(fileURLWithPath: root, isDirectory: true)
                .standardizedFileURL
                .appendingPathComponent("MingStarSoftDesktop", isDirectory: true)
                .appendingPathComponent("jobs", isDirectory: true)
        }
        return local
    }

    static func refreshRoots() {
        dataRoot = resolveDataRoot()
        jobsRoot = resolveJobsRoot()
    }

    static func resolveAsset(_ name: String) -> URL? {
        let fm = FileManager.default
        let exeDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        var candidates: [URL] = [
            baseDir.appendingPathComponent(name),
            baseDir.deletingLastPathComponent().appendingPathComponent(name),
            exeDir.appendingPathComponent(name),
            exeDir.appendingPathComponent("runtime").appendingPathComponent(name),
            exeDir.deletingLastPathComponent().appendingPathComponent(name),
            exeDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(name)
        ]
        if let res = Bundle.main.resourceURL {
            candidates.insert(res.appendingPathComponent("runtime").appendingPathComponent(name), at: 0)
            candidates.insert(res.appendingPathComponent(name), at: 1)
        }
        if let cwd = fm.currentDirectoryPath as String? {
            let cwdURL = URL(fileURLWithPath: cwd, isDirectory: true)
            candidates.append(cwdURL.appendingPathComponent("desktop/dist-macos/MingStarSoftDesktop.app/Contents/Resources/runtime").appendingPathComponent(name))
            candidates.append(cwdURL.appendingPathComponent("desktop/dist").appendingPathComponent(name))
            candidates.append(cwdURL.appendingPathComponent("desktop").appendingPathComponent(name))
            candidates.append(cwdURL.appendingPathComponent("desktop/dist-macos").appendingPathComponent(name))
            candidates.append(cwdURL.appendingPathComponent("desktop/assets").appendingPathComponent(name))
            candidates.append(cwdURL.appendingPathComponent(name))
        }
        for url in candidates {
            if fm.fileExists(atPath: url.path) { return url.standardizedFileURL }
        }
        return nil
    }

    static func loadControlSpec() throws -> ControlSpec {
        guard let url = resolveAsset("controls.json") else {
            throw StarSoftError("缺少组件 controls.json，请重新构建 macOS 应用。")
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(ControlSpec.self, from: data)
    }

    static func findNodeExecutable() -> String {
        let fm = FileManager.default
        if let bundled = resolveAsset("node"), fm.isExecutableFile(atPath: bundled.path) {
            return bundled.path
        }
        if let envNode = ProcessInfo.processInfo.environment["STARSOFT_NODE"],
           fm.isExecutableFile(atPath: envNode) {
            return envNode
        }
        let fixed = [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
            "/opt/local/bin/node"
        ]
        for c in fixed where fm.isExecutableFile(atPath: c) { return c }
        let pathEnv = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for dir in pathEnv.split(separator: ":") {
            let p = String(dir) + "/node"
            if fm.isExecutableFile(atPath: p) { return p }
        }
        // Check ~/.nvm/versions/node/*/bin/node
        let nvmRoot = NSHomeDirectory() + "/.nvm/versions/node"
        if let vers = try? fm.contentsOfDirectory(atPath: nvmRoot).sorted(by: >) {
            for v in vers {
                let p = "\(nvmRoot)/\(v)/bin/node"
                if fm.isExecutableFile(atPath: p) { return p }
            }
        }
        return "/opt/homebrew/bin/node"
    }

    static func findPhotoshopApp() -> URL? {
        let fm = FileManager.default
        // 1. Running Photoshop instance
        for app in NSWorkspace.shared.runningApplications {
            if let bid = app.bundleIdentifier, bid.hasPrefix("com.adobe.Photoshop"), let url = app.bundleURL {
                return url
            }
        }
        // 2. Saved path
        if let saved = try? String(contentsOf: psPathFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"")),
           !saved.isEmpty,
           fm.fileExists(atPath: saved) {
            return URL(fileURLWithPath: saved)
        }
        // 3. Scan /Applications/Adobe Photoshop*/*.app
        let appsDir = URL(fileURLWithPath: "/Applications", isDirectory: true)
        var found: [URL] = []
        if let items = try? fm.contentsOfDirectory(at: appsDir, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix("Adobe Photoshop") {
                if item.pathExtension == "app" {
                    found.append(item)
                } else if let sub = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                    for s in sub where s.pathExtension == "app" && s.lastPathComponent.hasPrefix("Adobe Photoshop") {
                        found.append(s)
                    }
                }
            }
        }
        if !found.isEmpty {
            found.sort { a, b in
                let ba = a.lastPathComponent.localizedCaseInsensitiveContains("Beta")
                let bb = b.lastPathComponent.localizedCaseInsensitiveContains("Beta")
                if ba != bb { return !ba }
                return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedDescending
            }
            return found[0]
        }
        return nil
    }

    static func newJobDirectory() throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: jobsRoot, withIntermediateDirectories: true)
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss-"
        let id = df.string(from: Date()) + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(6))
        let dir = jobsRoot.appendingPathComponent(id, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func cleanupOldJobs() {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: jobsRoot, includingPropertiesForKeys: [.contentModificationDateKey, .isSymbolicLinkKey]) else { return }
        let regex = try? NSRegularExpression(pattern: "^\\d{8}-\\d{6}-[a-f0-9]{6}$")
        let cutoff = Date().addingTimeInterval(-12 * 3600)
        for url in dirs {
            let name = url.lastPathComponent
            let range = NSRange(name.startIndex..., in: name)
            guard regex?.firstMatch(in: name, range: range) != nil else { continue }
            guard let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isSymbolicLinkKey]),
                  vals.isSymbolicLink != true,
                  let mtime = vals.contentModificationDate,
                  mtime < cutoff else { continue }
            try? fm.removeItem(at: url)
        }
    }
}
