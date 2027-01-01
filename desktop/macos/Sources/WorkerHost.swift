// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation

final class WorkerHost {
    private var process: Process?
    private var stdinPipe: Pipe?
    private let lock = NSLock()
    private var pending: CheckedContinuation<[String: Any], Error>?
    private var stderrBuf = ""

    var onProgress: ((Int, String) -> Void)?

    func start(jobDir: URL) throws {
        stop()
        let nodeExe = AppPaths.findNodeExecutable()
        guard FileManager.default.isExecutableFile(atPath: nodeExe) else {
            throw StarSoftError("未找到 Node.js 运行环境（\(nodeExe)），请安装 Node.js 18+ 或打包随附运行时。")
        }
        guard let workerURL = AppPaths.resolveAsset("worker.cjs") else {
            throw StarSoftError("缺少计算进程 worker.cjs。")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: nodeExe)
        proc.arguments = [workerURL.path, jobDir.path]
        proc.currentDirectoryURL = workerURL.deletingLastPathComponent()

        var env = ProcessInfo.processInfo.environment
        env["STARSOFT_DATA_ROOT"] = AppPaths.dataRoot.path
        if AppPaths.preferLowMemory {
            env["STARSOFT_LOW_MEMORY"] = "1"
        } else {
            env.removeValue(forKey: "STARSOFT_LOW_MEMORY")
        }
        proc.environment = env

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        lock.lock()
        self.process = proc
        self.stdinPipe = inPipe
        self.stderrBuf = ""
        lock.unlock()

        let capturedProc = proc

        // Read stdout line-by-line on dedicated background queue (supports arbitrary line lengths)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fh = outPipe.fileHandleForReading
            var buffer = Data()
            while true {
                let chunk = fh.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer.subdata(in: buffer.startIndex..<nl)
                    buffer.removeSubrange(buffer.startIndex...nl)
                    guard !lineData.isEmpty else { continue }
                    self?.handleStdoutLine(lineData, from: capturedProc)
                }
            }
            if !buffer.isEmpty {
                self?.handleStdoutLine(buffer, from: capturedProc)
            }
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fh = errPipe.fileHandleForReading
            while true {
                let chunk = fh.availableData
                if chunk.isEmpty { break }
                if let str = String(data: chunk, encoding: .utf8), !str.isEmpty {
                    self?.lock.lock()
                    self?.stderrBuf += str
                    self?.lock.unlock()
                }
            }
        }

        proc.terminationHandler = { [weak self] p in
            guard let self = self else { return }
            self.lock.lock()
            let isCurrent = (self.process === p)
            let cont = isCurrent ? self.pending : nil
            if isCurrent { self.pending = nil }
            let errText = self.stderrBuf.trimmingCharacters(in: .whitespacesAndNewlines)
            self.lock.unlock()
            if let cont = cont {
                let msg = errText.isEmpty ? "计算进程意外退出（exit \(p.terminationStatus)）。" : errText
                cont.resume(throwing: StarSoftError(msg))
            }
        }

        try proc.run()
    }

    private func handleStdoutLine(_ data: Data, from proc: Process) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let kind = obj["kind"] as? String else { return }
        if kind == "progress" {
            let pct = (obj["percent"] as? NSNumber)?.intValue ?? 0
            let msg = obj["message"] as? String ?? ""
            let cb = self.onProgress
            DispatchQueue.main.async { cb?(pct, msg) }
            return
        }
        lock.lock()
        guard self.process === proc else {
            lock.unlock()
            return
        }
        let cont = self.pending
        self.pending = nil
        lock.unlock()
        guard let cont = cont else { return }
        if kind == "error" {
            let msg = obj["message"] as? String ?? "计算失败"
            cont.resume(throwing: StarSoftError(msg))
        } else {
            cont.resume(returning: obj)
        }
    }

    func send(_ cmd: [String: Any]) async throws -> [String: Any] {
        let jsonData = try JSONSerialization.data(withJSONObject: cmd)
        var line = jsonData
        line.append(0x0A)

        return try await withCheckedThrowingContinuation { cont in
            lock.lock()
            guard let proc = self.process, proc.isRunning, let inPipe = self.stdinPipe else {
                lock.unlock()
                cont.resume(throwing: StarSoftError("计算进程未启动。"))
                return
            }
            if self.pending != nil {
                lock.unlock()
                cont.resume(throwing: StarSoftError("上一轮计算尚未结束。"))
                return
            }
            self.pending = cont
            lock.unlock()

            do {
                try inPipe.fileHandleForWriting.write(contentsOf: line)
            } catch {
                lock.lock()
                let stillPending = self.pending
                self.pending = nil
                lock.unlock()
                if stillPending != nil {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        lock.lock()
        let cont = pending
        pending = nil
        let proc = process
        let inPipe = stdinPipe
        process = nil
        stdinPipe = nil
        lock.unlock()

        if let cont = cont {
            cont.resume(throwing: CancellationError())
        }
        if let inPipe = inPipe {
            try? inPipe.fileHandleForWriting.close()
        }
        if let proc = proc, proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(0.8)
            while proc.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.02)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }
    }

    deinit { stop() }
}
