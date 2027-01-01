// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation
import CoreGraphics
import CryptoKit

struct LabOptions: Codable, Equatable {
    var device: String = "auto"
    var conv: Bool = true
    var separate: Bool = true
    var noise: Bool = false
    var unscreen: Bool = false
    var ansp: Bool = true
    var correctOnly: Bool = false
    var ss: Double = 0.35
    var ash: Double = 0.0
    var sn: Double = 0.25
    var nsd: Double = 3.0
    var dn: Double = 0.50
    var iterations: Int = 1

    func outputs() -> [String] {
        var names: [String] = []
        if conv { names.append("conv") }
        if noise { names.append("noise") }
        if separate { names.append("bg"); names.append("in") }
        return names
    }

    func toDict() -> [String: Any] {
        [
            "device": device, "conv": conv, "separate": separate, "noise": noise,
            "unscreen": unscreen, "ansp": ansp, "correctOnly": correctOnly,
            "ss": ss, "ash": ash, "sn": sn, "nsd": nsd, "dn": dn, "iterations": iterations
        ]
    }
}

struct LabProgress {
    let stage: String
    let message: String
    let device: String
    let tile: Int
    let count: Int
    let fraction: Double
    let seconds: Double
}

struct IntRect: Equatable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
}

final class LabOutput {
    let folder: URL
    let rect: IntRect
    let options: LabOptions
    let full: Bool
    var exact: Bool = false
    var device: String = ""
    var seconds: Double = 0

    init(folder: URL, rect: IntRect, options: LabOptions, full: Bool) {
        self.folder = folder
        self.rect = rect
        self.options = options
        self.full = full
    }

    func planeFolder(for key: String) -> URL {
        (exact && key == "bg") ? folder.appendingPathComponent("matched", isDirectory: true) : folder
    }
}

enum LabEngine {
    static let backendUrl = "https://github.com/Indigo2233/InDe-Suite/releases/download/v1.0.3-local/InDe-1.0.3-local-windows-x64.zip"
    static let backendReleasePage = "https://github.com/Indigo2233/InDe-Suite/releases/tag/v1.0.3-local"
    static let backendZipSha256 = "e5d591e37192e90907eb30ecd88e6445b1e85e51c859651eefaaf259ddd3edfb"
    static let planes = ["conv", "noise", "bg", "in"]

    static var managedBackendRoot: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("MingStarSoftDesktop/Lab", isDirectory: true)
    }

    static var managedBackendDir: URL {
        managedBackendRoot.appendingPathComponent("InDeBackend", isDirectory: true)
    }

    static func saveJSON(_ obj: Any, in dir: URL, name: String) throws {
        let data = try JSONSerialization.data(withJSONObject: obj)
        try data.write(to: dir.appendingPathComponent(name), options: .atomic)
    }

    static func validateBackendDir(_ dir: URL) -> Bool {
        let fm = FileManager.default
        let required = [
            "engine/run_models.py", "tools/inde_runtime.py", "tools/inde_worker.py",
            "engine/models/InDeConv.onnx",
            "engine/models/InDeNoise.onnx",
            "engine/models/InDeStars.onnx"
        ]
        for rel in required {
            if !fm.fileExists(atPath: dir.appendingPathComponent(rel).path) { return false }
        }
        return findPython(for: dir) != nil
    }

    static func findPython(for dir: URL? = nil) -> String? {
        let fm = FileManager.default
        let bundled = dir.map { base in
            ["runtime/venv/bin/python3", "runtime/bin/python3", "runtime/python3"].map {
                base.appendingPathComponent($0).path
            }
        } ?? []
        let candidates = bundled + [
            "/Library/Frameworks/Python.framework/Versions/3.12/bin/python3",
            "/Library/Frameworks/Python.framework/Versions/3.13/bin/python3",
            "/opt/homebrew/bin/python3.12",
            "/opt/homebrew/bin/python3.13",
            "/opt/homebrew/bin/python3.11",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3.12",
            "/usr/local/bin/python3.13",
            "/usr/local/bin/python3.11",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        for py in candidates where fm.isExecutableFile(atPath: py) {
            return py
        }
        return nil
    }

    static func checkInstallEnvironment() throws {
        // Probe the interpreter that a fresh installation will use, excluding any old Lab venv.
        let hint = "请先从 python.org 安装 macOS 版 Python 3.12，重新打开应用后再安装 Lab。已有双 TIFF 可直接精调。"
        guard let py = findPython() else { throw StarSoftError(hint) }
        if py == "/usr/bin/python3" {
            let tools = Process()
            tools.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
            tools.arguments = ["-p"]
            tools.standardOutput = FileHandle.nullDevice
            tools.standardError = FileHandle.nullDevice
            try tools.run()
            tools.waitUntilExit()
            guard tools.terminationStatus == 0 else { throw StarSoftError(hint) }
        }
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: py)
        probe.arguments = ["-I", "-B", "-c", "import venv"]
        try probe.run()
        probe.waitUntilExit()
        guard probe.terminationStatus == 0 else { throw StarSoftError(hint) }
    }

    static func tryBackend() -> (backend: URL, python: String)? {
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["STARSOFT_LAB_BACKEND"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        let bundleRoot = Bundle.main.bundleURL.deletingLastPathComponent()
        candidates.append(bundleRoot.appendingPathComponent("Lab/InDeBackend", isDirectory: true))
        candidates.append(bundleRoot.deletingLastPathComponent().appendingPathComponent("Lab/InDeBackend", isDirectory: true))
        candidates.append(AppPaths.baseDir.appendingPathComponent("Lab/InDeBackend", isDirectory: true))
        candidates.append(AppPaths.baseDir.deletingLastPathComponent().appendingPathComponent("Lab/InDeBackend", isDirectory: true))
        candidates.append(managedBackendDir)
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        candidates.append(appSupport.appendingPathComponent("StarSoftDesktop/Lab/InDeBackend", isDirectory: true))
        candidates.append(AppPaths.dataRoot.appendingPathComponent("Lab/InDeBackend", isDirectory: true))

        for dir in candidates {
            if validateBackendDir(dir), let py = findPython(for: dir) {
                return (dir.standardizedFileURL, py)
            }
        }
        return nil
    }

    static func findBackend() throws -> (backend: URL, python: String) {
        if let found = tryBackend() { return found }
        throw StarSoftError("缺少 Lab 离线组件。请在 Lab 窗口点击「自动下载并安装」或「导入本地 ZIP」。")
    }

    static func computeSha256(fileURL: URL, basePct: Double, spanPct: Double, isCancelled: () -> Bool, progress: (Double, String) -> Void) throws -> String {
        let fh = try FileHandle(forReadingFrom: fileURL)
        defer { try? fh.close() }
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let total = max(Int64(1), (attrs[.size] as? NSNumber)?.int64Value ?? 1)
        var done: Int64 = 0
        var hasher = SHA256()
        while true {
            if isCancelled() { throw CancellationError() }
            guard let chunk = try fh.read(upToCount: 131_072), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            done += Int64(chunk.count)
            let pct = Int(100 * done / total)
            progress(basePct + spanPct * Double(done) / Double(total), "校验安装包 SHA-256   \(pct)%")
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    static func installBackendFromZip(
        zipURL: URL,
        verifyOfficialSha256: Bool,
        isCancelled: () -> Bool,
        progress: (Double, String) -> Void,
        targetRoot: URL? = nil,
        dependencyRunner: ((String, [String]) throws -> Bool)? = nil
    ) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: zipURL.path) else {
            throw StarSoftError("未找到指定的 ZIP 安装包。")
        }
        let root = targetRoot ?? managedBackendRoot
        if verifyOfficialSha256 {
            let actual = try computeSha256(fileURL: zipURL, basePct: 0, spanPct: 18, isCancelled: isCancelled, progress: progress)
            guard actual.caseInsensitiveCompare(backendZipSha256) == .orderedSame else {
                throw StarSoftError("安装包 SHA-256 校验失败，请重新下载官方 InDe 1.0.3 安装包。")
            }
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let uid = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let staging = root.appendingPathComponent("InDeBackend.staging-\(uid)", isDirectory: true)
        let dest = root.appendingPathComponent("InDeBackend", isDirectory: true)
        let backup = root.appendingPathComponent("InDeBackend.old-\(uid)", isDirectory: true)
        var movedStaging = false

        defer {
            if !movedStaging { try? fm.removeItem(at: staging) }
        }

        do {
            let tempUnzip = root.appendingPathComponent("InDeUnzip-\(uid)", isDirectory: true)
            try fm.createDirectory(at: tempUnzip, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tempUnzip) }

            progress(verifyOfficialSha256 ? 22 : 10, "正在解压官方 InDe 1.0.3 安装包…")
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-q", "-o", zipURL.path, "-d", tempUnzip.path]
            try unzip.run()
            while unzip.isRunning {
                if isCancelled() { unzip.terminate(); throw CancellationError() }
                Thread.sleep(forTimeInterval: 0.08)
            }
            guard unzip.terminationStatus == 0 else {
                throw StarSoftError("解压安装包失败（unzip 退出码 \(unzip.terminationStatus)）。")
            }

            // Locate InDeBackend directory containing engine/run_models.py
            var foundBackend: URL? = nil
            if let enumerator = fm.enumerator(at: tempUnzip, includingPropertiesForKeys: [.isDirectoryKey]) {
                for case let url as URL in enumerator {
                    if url.lastPathComponent == "InDeBackend",
                       fm.fileExists(atPath: url.appendingPathComponent("engine/run_models.py").path) {
                        foundBackend = url
                        break
                    }
                }
            }
            guard let srcBackend = foundBackend else {
                throw StarSoftError("压缩包内未找到 InDeBackend/engine/run_models.py，请选择官方 InDe-1.0.3-local-windows-x64.zip。")
            }

            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            progress(68, "正在提取跨平台 ONNX 模型与引擎…")
            for sub in ["engine", "tools", "catalog.json"] {
                let s = srcBackend.appendingPathComponent(sub)
                if fm.fileExists(atPath: s.path) {
                    try fm.copyItem(at: s, to: staging.appendingPathComponent(sub))
                }
            }
            if isCancelled() { throw CancellationError() }
            guard validateBackendDir(staging) else {
                throw StarSoftError("解压后的组件不完整（缺少核心 ONNX 模型或 Python 运行环境）。")
            }

            progress(78, "正在放置模型文件…")
            if fm.fileExists(atPath: dest.path) { try fm.moveItem(at: dest, to: backup) }
            try fm.moveItem(at: staging, to: dest)
            movedStaging = true

            // Keep the previous installation until the actual isolated
            // interpreter can import both dependencies. A venv is configured
            // at its final path so that its executable paths stay valid.
            func run(_ executable: String, _ args: [String]) throws -> Bool {
                if let dependencyRunner { return try dependencyRunner(executable, args) }
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = args
                try process.run()
                while process.isRunning {
                    if isCancelled() {
                        process.terminate()
                        process.waitUntilExit()
                        throw CancellationError()
                    }
                    Thread.sleep(forTimeInterval: 0.08)
                }
                return process.terminationStatus == 0
            }
            progress(82, "正在检查 macOS Python / ONNX Runtime 环境…")
            let probe = ["-I", "-B", "-c", "import numpy, onnxruntime"]
            guard let py = findPython(for: dest) else { throw StarSoftError("未找到可用的 Python 3。") }
            if try !run(py, probe) {
                let venv = dest.appendingPathComponent("runtime/venv", isDirectory: true)
                let venvPy = venv.appendingPathComponent("bin/python3").path
                progress(86, "正在配置独立 Python 环境…")
                guard try run(py, ["-I", "-m", "venv", venv.path]),
                      try run(venvPy, ["-I", "-m", "pip", "--isolated", "install", "--quiet", "numpy", "onnxruntime"]),
                      try run(venvPy, probe) else {
                    throw StarSoftError("Lab 依赖配置失败。请检查 Python 3 环境和网络连接。")
                }
            }
            if isCancelled() { throw CancellationError() }
            let parentSrc = srcBackend.deletingLastPathComponent()
            for doc in ["NOTICE.md", "README.md"] {
                if let data = try? Data(contentsOf: parentSrc.appendingPathComponent(doc)) {
                    try? data.write(to: root.appendingPathComponent(doc), options: .atomic)
                }
            }
            if fm.fileExists(atPath: backup.path) { try? fm.removeItem(at: backup) }
            progress(100, "Lab AI 组件安装完成。")
            return dest
        } catch {
            if movedStaging {
                try fm.moveItem(at: dest, to: staging)
                movedStaging = false
            }
            if !fm.fileExists(atPath: dest.path) && fm.fileExists(atPath: backup.path) {
                try? fm.moveItem(at: backup, to: dest)
            }
            throw error
        }
    }

    @discardableResult
    static func downloadAndInstallBackend(
        isCancelled: @escaping () -> Bool,
        progress: @escaping (Double, String) -> Void,
        targetRoot: URL? = nil
    ) async throws -> URL {
        let fm = FileManager.default
        let root = targetRoot ?? managedBackendRoot
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let uid = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        try checkInstallEnvironment()
        let tmpZip = root.appendingPathComponent("InDe-download-\(uid).zip.part")
        defer { try? fm.removeItem(at: tmpZip) }

        guard let url = URL(string: backendUrl) else { throw StarSoftError("下载地址无效。") }
        var req = URLRequest(url: url)
        req.setValue("MingStarSoftDesktop/0.9.1-macOS", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 60

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw StarSoftError("下载失败（HTTP \(http.statusCode)），请改用「官方下载页」手动下载后点击「导入本地 ZIP…」。")
        }
        let expected = response.expectedContentLength > 0 ? response.expectedContentLength : 405_288_000
        fm.createFile(atPath: tmpZip.path, contents: nil)
        let outFH = try FileHandle(forWritingTo: tmpZip)
        defer { try? outFH.close() }

        var got: Int64 = 0
        var chunk = Data(capacity: 65536)
        var lastTick = Date.distantPast
        for try await b in bytes {
            if isCancelled() { throw CancellationError() }
            chunk.append(b)
            if chunk.count >= 65536 {
                try outFH.write(contentsOf: chunk)
                got += Int64(chunk.count)
                chunk.removeAll(keepingCapacity: true)
                let now = Date()
                if now.timeIntervalSince(lastTick) >= 0.12 {
                    lastTick = now
                    let frac = min(1.0, Double(got) / Double(expected))
                    let msg = String(format: "正在下载 Lab AI 组件   %.1f / %.1f MB  (%d%%)",
                                     Double(got) / 1_048_576.0, Double(expected) / 1_048_576.0, Int(frac * 100))
                    progress(frac * 72.0, msg)
                }
            }
        }
        if !chunk.isEmpty {
            try outFH.write(contentsOf: chunk)
            got += Int64(chunk.count)
        }
        try outFH.synchronize()
        if isCancelled() { throw CancellationError() }

        return try installBackendFromZip(zipURL: tmpZip, verifyOfficialSha256: true, isCancelled: isCancelled, progress: { p, msg in
            progress(72.0 + p * 0.28, msg)
        }, targetRoot: root)
    }

    static func discard(_ folder: URL?) {
        guard let folder = folder else { return }
        let path = folder.standardizedFileURL.path
        let root = AppPaths.jobsRoot.standardizedFileURL.path + "/"
        guard path.hasPrefix(root) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    static func bands(dir: URL, plane: String, width: Int, height: Int) throws -> [URL] {
        let fm = FileManager.default
        var list: [URL] = []
        for y in stride(from: 0, to: height, by: 256) {
            let url = dir.appendingPathComponent("\(plane)-\(y).bin")
            let expected = Int64(width) * Int64(min(256, height - y)) * 6
            let attrs = try fm.attributesOfItem(atPath: url.path)
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? -1
            guard size == expected else {
                throw StarSoftError("图像分带长度错误，无法使用 \(url.lastPathComponent)")
            }
            list.append(url)
        }
        return list
    }

    static func copyOriginal(to dir: URL, from activeJob: URL, original: SourceInfo, isCancelled: () -> Bool) throws -> SourceInfo {
        guard original.mode == "pair" else {
            throw StarSoftError("当前工程未保存独立的有星原图。")
        }
        let fm = FileManager.default
        var y = 0
        for part in try bands(dir: activeJob, plane: "in", width: original.width, height: original.height) {
            if isCancelled() { throw CancellationError() }
            try fm.copyItem(at: part, to: dir.appendingPathComponent("lab-src-\(y).bin"))
            y += 256
        }
        let next = SourceInfo()
        next.inputName = original.inputName; next.docName = original.docName
        next.inputPath = original.inputPath; next.backgroundPath = original.backgroundPath
        next.projectPath = original.projectPath
        next.width = original.width; next.height = original.height
        next.dpi = original.dpi; next.depth = original.depth
        next.profile = original.profile; next.iccBytes = original.iccBytes
        next.assumedSrgb = original.assumedSrgb
        if let icc = next.iccBytes {
            try icc.write(to: dir.appendingPathComponent("icc.bin"), options: .atomic)
        }
        try saveJSON([
            "w": next.width, "h": next.height, "dpi": next.dpi, "depth": next.depth,
            "profile": next.profile, "input": next.inputName
        ], in: dir, name: "lab-source.json")
        return next
    }

    static func readPs(dir: URL, meta: [String: Any]) throws -> SourceInfo {
        let src = SourceInfo()
        src.fromPhotoshop = true
        src.docId = (meta["docId"] as? NSNumber)?.intValue ?? 0
        src.docName = meta["name"] as? String ?? "Photoshop"
        src.inputName = meta["input"] as? String ?? "Layer"
        src.width = (meta["w"] as? NSNumber)?.intValue ?? 0
        src.height = (meta["h"] as? NSNumber)?.intValue ?? 0
        src.depth = (meta["depth"] as? NSNumber)?.intValue ?? 16
        src.dpi = (meta["dpi"] as? NSNumber)?.doubleValue ?? 300
        src.profile = meta["profile"] as? String ?? "sRGB IEC61966-2.1"
        src.iccBytes = ColorManager.findProfile(named: src.profile)
        if let icc = src.iccBytes {
            try icc.write(to: dir.appendingPathComponent("icc.bin"), options: .atomic)
        }
        return src
    }

    static func run(
        job: URL,
        source: SourceInfo,
        options: LabOptions,
        region: IntRect?,
        isCancelled: @escaping () -> Bool,
        onProgress: @escaping (LabProgress) -> Void
    ) throws -> LabOutput {
        if isCancelled() { throw CancellationError() }
        let (backend, python) = try findBackend()
        guard let script = AppPaths.resolveAsset("lab_runner.py") else {
            throw StarSoftError("缺少 lab_runner.py，请重新构建桌面端。")
        }
        let rect = region ?? IntRect(x: 0, y: 0, width: source.width, height: source.height)
        let dir = job.appendingPathComponent("lab-result-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        do {
            try saveJSON([
                "params": options.toDict(),
                "region": [rect.x, rect.y, rect.width, rect.height]
            ], in: dir, name: "request.json")

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: python)
            proc.arguments = ["-I", "-B", "-u", script.path, backend.path, dir.path]
            proc.currentDirectoryURL = dir
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            let result = LabOutput(folder: dir, rect: rect, options: options, full: region == nil)
            var devices: [String] = []
            var stderrText = ""
            let errLock = NSLock()

            DispatchQueue.global(qos: .utility).async {
                let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                if let s = String(data: data, encoding: .utf8) {
                    errLock.lock(); stderrText = s; errLock.unlock()
                }
            }

            try proc.run()

            // Monitor cancellation in parallel
            let cancelMonitor = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            cancelMonitor.schedule(deadline: .now() + .milliseconds(100), repeating: .milliseconds(100))
            cancelMonitor.setEventHandler {
                if isCancelled() && proc.isRunning {
                    proc.terminate()
                }
            }
            cancelMonitor.resume()
            defer { cancelMonitor.cancel() }

            let fh = outPipe.fileHandleForReading
            var buf = Data()
            var errorMsg: String? = nil
            var done = false
            while true {
                let chunk = fh.availableData
                if chunk.isEmpty { break }
                buf.append(chunk)
                while let nl = buf.firstIndex(of: 0x0A) {
                    let lineData = buf.subdata(in: buf.startIndex..<nl)
                    buf.removeSubrange(buf.startIndex...nl)
                    guard let s = String(data: lineData, encoding: .utf8), s.hasPrefix("{"),
                          let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any] else { continue }
                    let stage = obj["stage"] as? String ?? ""
                    let msg = obj["message"] as? String ?? ""
                    let dev = obj["device"] as? String ?? ""
                    let tile = (obj["tile"] as? NSNumber)?.intValue ?? 0
                    let count = (obj["count"] as? NSNumber)?.intValue ?? 0
                    let frac = (obj["fraction"] as? NSNumber)?.doubleValue ?? 0
                    let sec = (obj["seconds"] as? NSNumber)?.doubleValue ?? 0
                    if stage == "error" { errorMsg = msg; continue }
                    if stage == "done" { result.seconds = sec; done = true }
                    if tile == 1 && !dev.isEmpty && !devices.contains(dev) { devices.append(dev) }
                    let ev = LabProgress(stage: stage, message: msg, device: dev, tile: tile, count: count, fraction: frac, seconds: sec)
                    DispatchQueue.main.async { onProgress(ev) }
                }
            }
            proc.waitUntilExit()
            if isCancelled() { throw CancellationError() }
            guard proc.terminationStatus == 0, done,
                  FileManager.default.fileExists(atPath: dir.appendingPathComponent("result.json").path) else {
                errLock.lock(); let diag = stderrText; errLock.unlock()
                let tail = diag.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
                let reason = errorMsg ?? (tail.isEmpty ? "进程退出码 \(proc.terminationStatus)，可尝试切换 CPU。" : tail)
                throw StarSoftError("Lab 处理失败 · \(reason)")
            }
            result.device = devices.map { $0 == "dml" ? "DirectML" : ($0 == "coreml" ? "CoreML" : "CPU") }.joined(separator: " + ")
            for plane in options.outputs() {
                _ = try bands(dir: dir, plane: plane, width: rect.width, height: rect.height)
            }
            return result
        } catch {
            discard(dir)
            throw error
        }
    }

    // Memory-bounded banded scanline preview (safe for 300MP images)
    static func preview(
        job: URL,
        dir: URL,
        plane: String,
        source: SourceInfo,
        width: Int,
        height: Int,
        rect: IntRect,
        limit: Int,
        isCancelled: () -> Bool
    ) throws -> CGImage {
        let scale = min(1.0, Double(limit) / Double(max(rect.width, rect.height)))
        let w = max(1, Int(round(Double(rect.width) * scale)))
        let h = max(1, Int(round(Double(rect.height) * scale)))
        let columns = (0..<w).map { i in min(rect.width - 1, Int((Double(i) + 0.5) * Double(rect.width) / Double(w))) * 6 }
        var rgb = Data(count: w * h * 3)
        var line = 0

        try rgb.withUnsafeMutableBytes { dstRaw in
            let dst = dstRaw.bindMemory(to: UInt8.self)
            let startBand = (rect.y / 256) * 256
            for y in stride(from: startBand, to: rect.y + rect.height, by: 256) {
                if isCancelled() { throw CancellationError() }
                let bandURL = dir.appendingPathComponent("\(plane)-\(y).bin")
                let fh = try FileHandle(forReadingFrom: bandURL)
                defer { try? fh.close() }
                let rows = min(256, height - y)
                let attrs = try FileManager.default.attributesOfItem(atPath: bandURL.path)
                let len = (attrs[.size] as? NSNumber)?.int64Value ?? -1
                guard len == Int64(width) * Int64(rows) * 6 else {
                    throw StarSoftError("预览图像数据不完整。")
                }
                while line < h {
                    let local = rect.y + Int((Double(line) + 0.5) * Double(rect.height) / Double(h)) - y
                    if local >= rows { break }
                    let byteOff = UInt64(local * width + rect.x) * 6
                    try fh.seek(toOffset: byteOff)
                    guard let rowData = try fh.read(upToCount: rect.width * 6), rowData.count == rect.width * 6 else {
                        throw StarSoftError("预览读取分带时遇到意外结尾。")
                    }
                    rowData.withUnsafeBytes { srcRaw in
                        let src = srcRaw.bindMemory(to: UInt8.self)
                        var j = line * w * 3
                        for col in 0..<w {
                            var i = columns[col]
                            for _ in 0..<3 {
                                let u16 = (Int(src[i + 1]) << 8) | Int(src[i])
                                dst[j] = UInt8(min(255, (u16 + 128) / 257))
                                j += 1
                                i += 2
                            }
                        }
                    }
                    line += 1
                }
            }
        }
        return try ColorManager.makeDisplayCGImage(rgb: rgb, source: source, width: w, height: h)
    }

    // Exact 16-bit recombination: matched_bg = pre_separation - stars
    static func matchBackground(job: URL, source: SourceInfo, result: LabOutput, isCancelled: () -> Bool) throws {
        guard result.options.separate && !result.options.unscreen else {
            throw StarSoftError("精确重组仅适用于线性减淡。")
        }
        let fm = FileManager.default
        let dest = result.folder.appendingPathComponent("matched", isDirectory: true)
        if fm.fileExists(atPath: dest.path) { return }
        let pending = result.folder.appendingPathComponent("matched-tmp", isDirectory: true)
        try? fm.removeItem(at: pending)
        try fm.createDirectory(at: pending, withIntermediateDirectories: true)

        let w = result.rect.width, h = result.rect.height
        let prefix = result.options.noise ? "noise" : (result.options.conv ? "conv" : "lab-src")
        let isRaw = (prefix == "lab-src")
        let strideW = isRaw ? source.width : w
        let left = isRaw ? result.rect.x : 0
        let top = isRaw ? result.rect.y : 0

        var inputFH: FileHandle? = nil
        var currentInputBand = -1
        defer { try? inputFH?.close() }

        do {
            var offset = 0
            for file in try bands(dir: result.folder, plane: "in", width: w, height: h) {
                let pointsFH = try FileHandle(forReadingFrom: file)
                defer { try? pointsFH.close() }
                let outURL = pending.appendingPathComponent("bg-\(offset).bin")
                fm.createFile(atPath: outURL.path, contents: nil)
                let outFH = try FileHandle(forWritingTo: outURL)
                defer { try? outFH.close() }

                let rowEnd = min(offset + 256, h)
                for y in offset..<rowEnd {
                    if isCancelled() { throw CancellationError() }
                    let py = top + y
                    let bandY = (py / 256) * 256
                    if inputFH == nil || bandY != currentInputBand {
                        try? inputFH?.close()
                        let baseDir = isRaw ? job : result.folder
                        inputFH = try FileHandle(forReadingFrom: baseDir.appendingPathComponent("\(prefix)-\(bandY).bin"))
                        currentInputBand = bandY
                    }
                    let pos = UInt64((py % 256) * strideW + left) * 6
                    try inputFH?.seek(toOffset: pos)
                    guard let baseRow = try inputFH?.read(upToCount: w * 6), baseRow.count == w * 6,
                          let starsRow = try pointsFH.read(upToCount: w * 6), starsRow.count == w * 6 else {
                        throw StarSoftError("图像分带不完整。")
                    }
                    var outRow = Data(count: w * 6)
                    try baseRow.withUnsafeBytes { bp in
                        try starsRow.withUnsafeBytes { sp in
                            try outRow.withUnsafeMutableBytes { op in
                                let b = bp.bindMemory(to: UInt8.self)
                                let s = sp.bindMemory(to: UInt8.self)
                                let o = op.bindMemory(to: UInt8.self)
                                for j in stride(from: 0, to: w * 6, by: 2) {
                                    let bv = Int(b[j]) | (Int(b[j + 1]) << 8)
                                    let sv = Int(s[j]) | (Int(s[j + 1]) << 8)
                                    let v = bv - sv
                                    if v < 0 { throw StarSoftError("星点层与分离前图像不匹配。") }
                                    o[j] = UInt8(v & 0xFF)
                                    o[j + 1] = UInt8((v >> 8) & 0xFF)
                                }
                            }
                        }
                    }
                    try outFH.write(contentsOf: outRow)
                }
                offset += 256
            }
            if isCancelled() { throw CancellationError() }
            try fm.moveItem(at: pending, to: dest)
        } catch {
            try? fm.removeItem(at: pending)
            throw error
        }
    }

    static func prepare(
        job: URL,
        source: SourceInfo,
        output: LabOutput,
        psLinked: [String: Any]?,
        isCancelled: () -> Bool
    ) throws -> (jobDir: URL, info: SourceInfo) {
        guard output.full && output.options.separate else {
            throw StarSoftError("进入精调需要全图星点和无星背景。")
        }
        let fm = FileManager.default
        let linked = (psLinked != nil)
        let dir = linked ? job : output.folder
        let ready = try AppPaths.newJobDirectory()
        do {
            for plane in ["in", "bg"] {
                let srcDir = linked ? dir : output.planeFolder(for: plane)
                for part in try bands(dir: srcDir, plane: plane, width: source.width, height: source.height) {
                    if isCancelled() { throw CancellationError() }
                    try fm.copyItem(at: part, to: ready.appendingPathComponent(part.lastPathComponent))
                }
            }
            let metaSrc = dir.appendingPathComponent("source.json")
            let metaDst = ready.appendingPathComponent("source.json")
            if output.exact && !linked {
                var fields = (try JSONSerialization.jsonObject(with: Data(contentsOf: metaSrc)) as? [String: Any]) ?? [:]
                var labDict = (fields["lab"] as? [String: Any]) ?? [:]
                labDict["exact"] = true
                fields["lab"] = labDict
                try saveJSON(fields, in: ready, name: "source.json")
            } else {
                try fm.copyItem(at: metaSrc, to: metaDst)
            }
            if let icc = source.iccBytes {
                try icc.write(to: ready.appendingPathComponent("icc.bin"), options: .atomic)
            }
            let info = SourceInfo()
            info.fromPhotoshop = linked
            info.docId = linked ? source.docId : 0
            info.docName = source.docName
            info.width = source.width; info.height = source.height
            info.depth = linked ? source.depth : 16
            info.inputPath = source.inputPath; info.backgroundPath = source.backgroundPath
            info.projectPath = source.projectPath
            info.dpi = source.dpi; info.profile = source.profile
            info.assumedSrgb = source.assumedSrgb; info.iccBytes = source.iccBytes
            info.mode = "stars"; info.screen = output.options.unscreen
            info.inputName = (psLinked?["input"] as? String) ?? "InDeStars · 星点"
            info.backgroundName = (psLinked?["background"] as? String) ?? "InDeStars · 无星背景"
            if isCancelled() { throw CancellationError() }
            return (ready, info)
        } catch {
            discard(ready)
            throw error
        }
    }
}
