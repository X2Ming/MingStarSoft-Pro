// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Comprehensive macOS Native Test Suite for MingStarSoft Desktop · Lab 0.9.1 beta

import Cocoa
import Foundation

func check(_ cond: Bool, _ msg: String) throws {
    if !cond { throw StarSoftError("ASSERTION FAILED: \(msg)") }
}

func makeSyntheticSkyBuffers(w: Int, h: Int) -> (orig: Data, bg: Data) {
    var orig = Data(count: w * h * 6)
    var bg = Data(count: w * h * 6)
    let stars: [(Double, Double, Double, Double, Double, Double)] = [
        (120.3, 95.7, 3.8, 52000, 48000, 62000),
        (260.4, 180.2, 4.6, 61000, 42000, 26000),
        (380.8, 120.5, 3.1, 44000, 51000, 60000),
        (190.1, 240.6, 2.5, 35000, 38000, 42000),
        (430.2, 260.3, 4.2, 58000, 56000, 64000),
        (80.6, 210.4, 2.9, 39000, 32000, 24000),
        (310.5, 70.2, 3.5, 49000, 52000, 58000),
        (480.3, 190.8, 2.8, 37000, 41000, 47000)
    ]
    orig.withUnsafeMutableBytes { op in
        bg.withUnsafeMutableBytes { bp in
            let o = op.bindMemory(to: UInt16.self)
            let b = bp.bindMemory(to: UInt16.self)
            for y in 0..<h {
                for x in 0..<w {
                    let idx = (y * w + x) * 3
                    // Milky Way diagonal band + subtle sky gradient
                    let diag = abs(Double(x) * 0.6 - Double(y) + 40.0)
                    let mw = 14000.0 * exp(-(diag * diag) / 14000.0)
                    let br = UInt16(min(65535, Int(2600.0 + mw * 0.92 + Double(y) * 4.0)))
                    let bgv = UInt16(min(65535, Int(2900.0 + mw * 1.00 + Double(y) * 3.0)))
                    let bb = UInt16(min(65535, Int(3400.0 + mw * 1.12 + Double(y) * 2.0)))
                    var sr = 0.0, sg = 0.0, sb = 0.0
                    for s in stars {
                        let dx = Double(x) - s.0, dy = Double(y) - s.1
                        let r2 = dx * dx + dy * dy
                        if r2 < (s.2 * 6.0) * (s.2 * 6.0) {
                            let g = exp(-r2 / (2.0 * s.2 * s.2))
                            sr += s.3 * g; sg += s.4 * g; sb += s.5 * g
                        }
                    }
                    b[idx] = br.littleEndian
                    b[idx + 1] = bgv.littleEndian
                    b[idx + 2] = bb.littleEndian
                    o[idx] = UInt16(min(65535, Int(br) + Int(sr))).littleEndian
                    o[idx + 1] = UInt16(min(65535, Int(bgv) + Int(sg))).littleEndian
                    o[idx + 2] = UInt16(min(65535, Int(bb) + Int(sb))).littleEndian
                }
            }
        }
    }
    return (orig, bg)
}

func runAllTests() async throws {
    let fm = FileManager.default
    let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("starsoft-macos-test-\(UUID().uuidString.prefix(8))", isDirectory: true)
    try fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmpRoot) }

    setenv("STARSOFT_DATA_ROOT", tmpRoot.appendingPathComponent("data").path, 1)
    AppPaths.refreshRoots()

    // =========================================================================
    // TEST 1: ColorSync ICC Discovery, Validation & Display CGImage
    // =========================================================================
    print("[Test 1] ColorManager & ICC validation...")
    guard let srgbICC = ColorManager.findProfile(named: "sRGB IEC61966-2.1") else {
        throw StarSoftError("Failed to find sRGB ICC profile on macOS")
    }
    try ColorManager.validateICC(srgbICC)
    let desc = ColorManager.parseICCDescription(srgbICC) ?? ""
    try check(!desc.isEmpty, "ICC description must parse cleanly")
    var invalidRejected = false
    do { try ColorManager.validateICC(Data([1, 2, 3, 4])) }
    catch is StarSoftError { invalidRejected = true }
    try check(invalidRejected, "Invalid ICC should have been rejected")
    print("  PASS ICC profile '\(desc)' (\(srgbICC.count) bytes)")

    // =========================================================================
    // TEST 2: 16-bit RGB TIFF Lossless Round-trip (Zero pixel drift!)
    // =========================================================================
    print("[Test 2] 16-bit RGB TIFF write & banded read round-trip...")
    let w = 520, h = 320
    let (origU16, bgU16) = makeSyntheticSkyBuffers(w: w, h: h)
    let origBin = tmpRoot.appendingPathComponent("orig.u16")
    let bgBin = tmpRoot.appendingPathComponent("bg.u16")
    try origU16.write(to: origBin)
    try bgU16.write(to: bgBin)

    let origTiff = tmpRoot.appendingPathComponent("sky_orig.tif")
    let bgTiff = tmpRoot.appendingPathComponent("sky_bg.tif")
    try TiffIO.writeChecked(u16URL: origBin, outTiffURL: origTiff, width: w, height: h, dpi: 300, iccBytes: srgbICC, isCancelled: { false })
    try TiffIO.writeChecked(u16URL: bgBin, outTiffURL: bgTiff, width: w, height: h, dpi: 300, iccBytes: srgbICC, isCancelled: { false })

    let job1 = try AppPaths.newJobDirectory()
    let info = try TiffIO.loadTiffPairToJob(
        firstPath: origTiff.path, bgPath: bgTiff.path,
        firstIsStars: false, screenMode: false,
        jobDir: job1, isCancelled: { false }, progress: { _, _ in }
    )
    try check(info.width == w && info.height == h && info.depth == 16, "TIFF dimensions & depth mismatch")
    try check(info.iccBytes == srgbICC, "Embedded ICC bytes must round-trip identically")

    // Reassemble 256-row bands and compare bit-for-bit against original uint16 samples
    var reassembledOrig = Data()
    var reassembledBg = Data()
    for y in stride(from: 0, to: h, by: 256) {
        reassembledOrig.append(try Data(contentsOf: job1.appendingPathComponent("in-\(y).bin")))
        reassembledBg.append(try Data(contentsOf: job1.appendingPathComponent("bg-\(y).bin")))
    }
    try check(reassembledOrig == origU16, "16-bit TIFF orig pixels drifted during round-trip!")
    try check(reassembledBg == bgU16, "16-bit TIFF bg pixels drifted during round-trip!")
    print("  PASS 16-bit TIFF round-trip (\(w)x\(h), maxDiff = 0, exact ICC match)")

    // =========================================================================
    // TEST 3: Full WorkerHost End-to-End Session (GPU FP64, Curves, Zone U Point, Soft U Point, Inspect, Presets, Export)
    // =========================================================================
    print("[Test 3] WorkerHost full end-to-end session with macOS Native FP64 acceleration...")
    let spec = try AppPaths.loadControlSpec()
    let host = WorkerHost()
    try host.start(jobDir: job1)

    // 3a. Quick render with macOS Native FP64 acceleration
    let p = RenderParams()
    p.shrink = 50; p.boost = 55; p.soft = 50
    let r1 = try await host.send([
        "cmd": "render", "restore": true,
        "settings": p.toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: 0, useGpu: true, maskView: 0)
    ])
    try check((r1["kind"] as? String) == "ready", "Expected ready response")
    let gpuName = (r1["gpu"] as? String) ?? ""
    try check(gpuName.contains("Native FP64"), "Expected macOS Native FP64 accelerator, got '\(gpuName)' (err: \(r1["gpuError"] ?? ""))")
    let refs = (r1["refs"] as? NSNumber)?.intValue ?? 0
    try check(refs >= 6, "Expected >= 6 stars detected, got \(refs)")
    _ = try await host.send(["cmd": "accept"])

    let div = (r1["divisor"] as? NSNumber)?.intValue ?? 1
    let pw = (w + div - 1) / div, ph = (h + div - 1) / div
    let beforeImg = try ColorManager.displayCGImage(dir: job1, filename: "before.rgb", source: info, width: pw, height: ph)
    let afterImg = try ColorManager.displayCGImage(dir: job1, filename: "after.rgb", source: info, width: pw, height: ph)
    try check(beforeImg.width == pw && afterImg.height == ph, "Preview CGImage dimension mismatch")

    // 3b. Step 1 liveMask (Galaxy Zone U Point) + ACR liveCurve
    p.manual = true; p.step = 1
    p.detail = spec.controls.mapValues { $0[2] }
    p.inCurve = [[0, 0], [110, 72], [255, 255]]
    p.detail?["inCurveMode"] = 1
    let zMask = LocalMask()
    zMask.id = "z1"; zMask.name = "控制点 1"; zMask.kind = "point"; zMask.polarity = "add"
    zMask.cx = 0.5; zMask.cy = 0.5; zMask.rx = 0.25; zMask.ry = 0.18; zMask.op = 90
    p.zoneMasks = [zMask]

    let rStep1 = try await host.send([
        "cmd": "render", "restore": false,
        "settings": p.toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: 1, useGpu: true, maskView: 1)
    ])
    try check((rStep1["kind"] as? String) == "ready", "Step 1 render failed")
    _ = try await host.send(["cmd": "accept"])

    let rLiveMask = try await host.send([
        "cmd": "liveMask", "sky": 0, "skyBase": 0, "black": 20, "white": 60, "gamma": 122, "smooth": 4, "grad": 0,
        "zoneMasks": [zMask.toZoneDict()], "solo": true, "activeId": "z1", "maxDim": 640
    ])
    let mw = (rLiveMask["outW"] as? NSNumber)?.intValue ?? 0
    let mh = (rLiveMask["outH"] as? NSNumber)?.intValue ?? 0
    let grayData = try Data(contentsOf: job1.appendingPathComponent("live-mask.gray"))
    let grayImg = ColorManager.makeGrayCGImage(gray: grayData, width: mw, height: mh)
    try check(grayImg != nil && mw > 0 && mh > 0, "liveMask gray preview failed")

    let rLiveCurve = try await host.send([
        "cmd": "liveCurve", "inner": 60, "outer": 90, "sblend": 0, "detail": p.detail!,
        "inCurve": p.inCurve!, "rect": [0, 0, w, h], "maxDim": 600
    ])
    try check((rLiveCurve["kind"] as? String) == "live", "liveCurve failed")

    // 3c. Step 3 U Point Replace Softening + liveHits + 100% Native Inspect + liveSoft
    p.step = 3
    let uMask = LocalMask()
    uMask.id = "u1"; uMask.name = "控制点 1"; uMask.kind = "point"; uMask.polarity = "replace"
    uMask.source = "inherit"; uMask.cx = 260.4 / Double(w); uMask.cy = 180.2 / Double(h)
    uMask.rx = 0.14; uMask.ry = 0.14; uMask.op = 100
    uMask.model = 2; uMask.amount = spec.grades[3][0]; uMask.size = spec.grades[3][1]; uMask.swell = spec.grades[3][2]
    p.localMasks = [uMask]

    let rStep3 = try await host.send([
        "cmd": "render", "restore": false,
        "settings": p.toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: 2, useGpu: true, maskView: 0)
    ])
    try check((rStep3["kind"] as? String) == "ready", "Step 3 U Point render failed")
    _ = try await host.send(["cmd": "accept"])
    let frame3 = (rStep3["frame"] as? NSNumber)?.intValue ?? 3

    let rHits = try await host.send([
        "cmd": "liveHits",
        "settings": p.toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: frame3, useGpu: true, maskView: 0)
    ])
    try check((rHits["kind"] as? String) == "liveHits", "liveHits failed")
    try check(fm.fileExists(atPath: job1.appendingPathComponent("hits.bin").path), "hits.bin missing")
    try check(fm.fileExists(atPath: job1.appendingPathComponent("stars.idx").path), "stars.idx missing")

    let rInspect = try await host.send(["cmd": "inspect", "rect": [160, 80, 200, 180], "compare": true, "raw": false])
    try check((rInspect["kind"] as? String) == "native", "inspect failed")
    _ = try ColorManager.displayCGImage(dir: job1, filename: "reference.rgb", source: info, width: 200, height: 180)
    _ = try ColorManager.displayCGImage(dir: job1, filename: "inspect.rgb", source: info, width: 200, height: 180)

    let rLiveSoft = try await host.send([
        "cmd": "liveSoft", "rect": [160, 80, 200, 180],
        "settings": p.toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: frame3, useGpu: true, maskView: 0)
    ])
    try check((rLiveSoft["kind"] as? String) == "live", "liveSoft failed")

    // 3d. Personal Presets save / list / apply / delete
    let rSavePreset = try await host.send(["cmd": "preset", "op": "save", "name": "macOS 测试预设", "positions": true, "scope": "both"])
    guard let savedItem = rSavePreset["item"] as? [String: Any],
          let pid = savedItem["id"] as? String,
          let prev = savedItem["revision"] as? String else {
        throw StarSoftError("Preset save did not return item")
    }
    let rListPreset = try await host.send(["cmd": "preset", "op": "list"])
    try check(((rListPreset["items"] as? [[String: Any]])?.count ?? 0) == 1, "Preset list count mismatch")
    let rApplyPreset = try await host.send(["cmd": "preset", "op": "apply", "id": pid, "revision": prev, "confirm": true, "detail": p.detail!])
    try check(rApplyPreset["settings"] != nil, "Preset apply missing settings")
    _ = try await host.send(["cmd": "preset", "op": "delete", "id": pid, "revision": prev])

    // 3e. Export 16-bit TIFF + Export PS layered bands
    let rTiff = try await host.send(["cmd": "tiff", "track": false, "update": false, "cancelId": ""])
    try check((rTiff["kind"] as? String) == "tiff", "tiff export failed")
    let outTiff = tmpRoot.appendingPathComponent("final_out.tif")
    try TiffIO.writeChecked(u16URL: job1.appendingPathComponent("composite.u16"), outTiffURL: outTiff, width: w, height: h, dpi: 300, iccBytes: srgbICC, isCancelled: { false })
    try check(fm.fileExists(atPath: outTiff.path), "Final 16-bit TIFF not created")

    let rPs = try await host.send(["cmd": "ps", "track": true, "update": false, "cancelId": ""])
    try check((rPs["kind"] as? String) == "ps", "ps layered export failed")
    try check(fm.fileExists(atPath: job1.appendingPathComponent("output.json").path), "output.json missing")
    let after1 = try Data(contentsOf: job1.appendingPathComponent("after.rgb"))
    host.stop()
    print("  PASS WorkerHost full session (accelerator='\(gpuName)', refs=\(refs), curves, zone/soft U Point, inspect, presets, TIFF & PS export)")

    // =========================================================================
    // TEST 4: .msf ZIP Project Save, System unzip -t Verification, & Reopen Parity
    // =========================================================================
    print("[Test 4] .msf ZIP save, unzip -t check, and reopen parity...")
    let projURL = tmpRoot.appendingPathComponent("test_project.msf")
    try ProjectIO.save(dir: job1, destination: projURL, isCancelled: { false })

    // Verify archive compatibility using macOS system /usr/bin/unzip -t
    let unzipCheck = Process()
    unzipCheck.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    unzipCheck.arguments = ["-t", "-q", projURL.path]
    try unzipCheck.run()
    unzipCheck.waitUntilExit()
    try check(unzipCheck.terminationStatus == 0, "System unzip -t failed on .msf archive!")

    // Guard against overwriting source/project
    var sourceProtected = false
    do { try ProjectIO.guardOutput(target: origTiff, source: info) }
    catch is StarSoftError { sourceProtected = true }
    try check(sourceProtected, "guardOutput failed to reject source overwrite")

    let job2 = try AppPaths.newJobDirectory()
    let reopened = try ProjectIO.open(dir: job2, path: projURL, isCancelled: { false })
    try check(reopened.width == w && reopened.height == h, "Reopened dimensions mismatch")
    let hist = try HistoryList.load(dir: job2)
    try check(hist.version == 5 && hist.entries.count == 3, "Expected v5 history with 3 entries, got v\(hist.version) count=\(hist.entries.count)")

    let host2 = WorkerHost()
    try host2.start(jobDir: job2)
    _ = try await host2.send(["cmd": "render", "restore": true, "settings": ["gpu": true]])
    let after2 = try Data(contentsOf: job2.appendingPathComponent("after.rgb"))
    try check(after1 == after2, "Reopened .msf render pixels differ from original!")
    host2.stop()
    print("  PASS .msf ZIP round-trip & bit-exact reopen parity (3 history entries)")

    // =========================================================================
    // Single-source v4 and drag frames must not create a second undo entry.
    do {
        let folder = try AppPaths.newJobDirectory()
        let single = try TiffIO.loadTiffPairToJob(
            firstPath: origTiff.path, bgPath: "", photo: true, firstIsStars: false,
            screenMode: false, jobDir: folder, isCancelled: { false }, progress: { _, _ in })
        try check(single.mode == "photo" && !fm.fileExists(atPath: folder.appendingPathComponent("bg-0.bin").path), "Expected one plane")
        let singleHost = WorkerHost()
        try singleHost.start(jobDir: folder)
        defer { singleHost.stop() }
        let recipe = RenderParams()
        recipe.photo = true; recipe.manual = true; recipe.step = 1
        recipe.detail = spec.controls.mapValues { $0[2] }
        recipe.detail?["pfStyle"] = 4
        let request = recipe.toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: 0, useGpu: false, maskView: 0)
        _ = try await singleHost.send(["cmd": "render", "settings": request])
        _ = try await singleHost.send(["cmd": "accept"])
        let draft = try await singleHost.send(["cmd": "draft", "settings": request, "rect": [0,0,w,h]])
        try check(draft["kind"] as? String == "draft", "Missing photo draft")
        _ = try await singleHost.send(["cmd": "inspect", "rect": [0,0,w,h], "compare": true])
        _ = try await singleHost.send(["cmd": "tiff"])
        let raw = try Data(contentsOf: folder.appendingPathComponent("inspect.u16"))
        let printPixels = try Data(contentsOf: folder.appendingPathComponent("composite.u16"))
        try check(raw == printPixels, "Photo inspection differs from full output")
        let saved = tmpRoot.appendingPathComponent("photo.starsoft")
        try ProjectIO.save(dir: folder, destination: saved, isCancelled: { false })
        let fresh = try AppPaths.newJobDirectory()
        let restored = try ProjectIO.open(dir: fresh, path: saved, isCancelled: { false })
        let state = try HistoryList.load(dir: fresh)
        try check(restored.mode == "photo" && state.version == 4 && state.entries.count == 1, "Photo project history mismatch")
        print("  PASS single photo, U Point 4 history, transient frame and native inspection")
    }

    // TEST 5: Lab Single-TIFF Input, Exact 16-bit Recombination, Preview, Prepare, & Offline ZIP Installer
    // =========================================================================
    print("[Test 5] Lab readLab, matchBackground, preview, prepare, and offline ZIP install...")
    let labJob = try AppPaths.newJobDirectory()
    let labInfo = try TiffIO.readLab(filename: origTiff.path, dir: labJob, isCancelled: { false }, progress: { _ in })
    try check(labInfo.width == w && labInfo.height == h, "readLab dimensions mismatch")

    // Simulate Lab separation output (bg + stars where stars = orig - bg)
    let resDir = labJob.appendingPathComponent("lab-result-" + String(repeating: "a", count: 32), isDirectory: true)
    try fm.createDirectory(at: resDir, withIntermediateDirectories: true)
    for y in stride(from: 0, to: h, by: 256) {
        let rows = min(256, h - y)
        let srcBand = try Data(contentsOf: labJob.appendingPathComponent("lab-src-\(y).bin"))
        let bgBand = try Data(contentsOf: job1.appendingPathComponent("bg-\(y).bin"))
        var starsBand = Data(count: rows * w * 6)
        var perturbedBg = bgBand
        srcBand.withUnsafeBytes { sp in
            bgBand.withUnsafeBytes { bp in
                starsBand.withUnsafeMutableBytes { stp in
                    perturbedBg.withUnsafeMutableBytes { pbp in
                        let s = sp.bindMemory(to: UInt16.self)
                        let b = bp.bindMemory(to: UInt16.self)
                        let st = stp.bindMemory(to: UInt16.self)
                        let pb = pbp.bindMemory(to: UInt16.self)
                        for i in 0..<(rows * w * 3) {
                            let sv = Int(UInt16(littleEndian: s[i]))
                            let bv = Int(UInt16(littleEndian: b[i]))
                            let diff = max(0, sv - bv)
                            st[i] = UInt16(diff).littleEndian
                            pb[i] = UInt16(max(0, bv - 10)).littleEndian // simulate slight AI residual
                        }
                    }
                }
            }
        }
        try perturbedBg.write(to: resDir.appendingPathComponent("bg-\(y).bin"))
        try starsBand.write(to: resDir.appendingPathComponent("in-\(y).bin"))
    }
    try LabEngine.saveJSON(["w": w, "h": h, "mode": "stars", "screen": false, "profile": labInfo.profile, "depth": 16, "dpi": 300, "lab": ["version": 1]], in: resDir, name: "source.json")

    let labOpts = LabOptions(device: "cpu", conv: false, separate: true, noise: false, unscreen: false)
    let labOut = LabOutput(folder: resDir, rect: IntRect(x: 0, y: 0, width: w, height: h), options: labOpts, full: true)
    try LabEngine.matchBackground(job: labJob, source: labInfo, result: labOut, isCancelled: { false })
    labOut.exact = true

    // Verify matched_bg + stars == lab_src for every single channel!
    for y in stride(from: 0, to: h, by: 256) {
        let srcBand = try Data(contentsOf: labJob.appendingPathComponent("lab-src-\(y).bin"))
        let mBg = try Data(contentsOf: labOut.planeFolder(for: "bg").appendingPathComponent("bg-\(y).bin"))
        let st = try Data(contentsOf: resDir.appendingPathComponent("in-\(y).bin"))
        srcBand.withUnsafeBytes { sp in
            mBg.withUnsafeBytes { mp in
                st.withUnsafeBytes { stp in
                    let s = sp.bindMemory(to: UInt16.self)
                    let m = mp.bindMemory(to: UInt16.self)
                    let t = stp.bindMemory(to: UInt16.self)
                    for i in 0..<(srcBand.count / 2) {
                        let sum = Int(UInt16(littleEndian: m[i])) + Int(UInt16(littleEndian: t[i]))
                        precondition(sum == Int(UInt16(littleEndian: s[i])), "Exact recombination mismatch")
                    }
                }
            }
        }
    }
    let labPreview = try LabEngine.preview(job: labJob, dir: labOut.planeFolder(for: "bg"), plane: "bg", source: labInfo, width: w, height: h, rect: IntRect(x: 0, y: 0, width: w, height: h), limit: 320, isCancelled: { false })
    try check(labPreview.width == 320, "Lab preview width mismatch")

    let (readyJob, readyInfo) = try LabEngine.prepare(job: labJob, source: labInfo, output: labOut, psLinked: nil, isCancelled: { false })
    try check(readyInfo.mode == "stars" && fm.fileExists(atPath: readyJob.appendingPathComponent("in-0.bin").path), "Lab prepare failed")

    // Test offline ZIP installer layout extraction (mock InDeBackend ZIP)
    let mockSrc = tmpRoot.appendingPathComponent("mock-inde-pkg/InDe-1.0.3/InDeBackend/engine/models", isDirectory: true)
    try fm.createDirectory(at: mockSrc, withIntermediateDirectories: true)
    try "# mock\n".write(to: mockSrc.deletingLastPathComponent().appendingPathComponent("run_models.py"), atomically: true, encoding: .utf8)
    for model in ["InDeConv.onnx", "InDeNoise.onnx", "InDeStars.onnx"] {
        try Data("onnx".utf8).write(to: mockSrc.appendingPathComponent(model))
    }
    let tools = mockSrc.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tools")
    try fm.createDirectory(at: tools, withIntermediateDirectories: true)
    for module in ["inde_worker.py", "inde_runtime.py"] {
        try "# mock\n".write(to: tools.appendingPathComponent(module), atomically: true, encoding: .utf8)
    }
    let mockZip = tmpRoot.appendingPathComponent("mock-inde.zip")
    let zipProc = Process()
    zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    zipProc.currentDirectoryURL = tmpRoot.appendingPathComponent("mock-inde-pkg")
    zipProc.arguments = ["-q", "-r", mockZip.path, "InDe-1.0.3"]
    try zipProc.run(); zipProc.waitUntilExit()
    let installTarget = tmpRoot.appendingPathComponent("installed-lab", isDirectory: true)
    let installedDir = try LabEngine.installBackendFromZip(zipURL: mockZip, verifyOfficialSha256: false, isCancelled: { false }, progress: { _, _ in }, targetRoot: installTarget, dependencyRunner: { _, _ in true })
    let marker = installedDir.appendingPathComponent("previous.txt")
    try Data("previous".utf8).write(to: marker)
    var dependencyFailure = false
    do {
        _ = try LabEngine.installBackendFromZip(zipURL: mockZip, verifyOfficialSha256: false, isCancelled: { false }, progress: { _, _ in }, targetRoot: installTarget, dependencyRunner: { _, _ in false })
    } catch { dependencyFailure = true }
    try check(dependencyFailure && fm.fileExists(atPath: marker.path), "A failed Python environment replaced the previous backend")
    try check(LabEngine.validateBackendDir(installedDir), "Installed mock Lab backend failed validation")
    print("  PASS Lab readLab, 16-bit exact recombination, preview, editor handoff & offline ZIP installer")

    // =========================================================================
    // TEST 6: AppKit UI Offscreen Instantiation, Curve Spline, Viewport Math & Photoshop Detection
    // =========================================================================
    print("[Test 6] AppKit MainWindowController, LabWindowController, Viewport math & Photoshop discovery...")
    await MainActor.run {
        _ = NSApplication.shared
        let mainWin = MainWindowController()
        mainWin.window?.layoutIfNeeded()
        // Test quick -> manual -> steps -> U Point add/dup/delete
        mainWin.switchMode(manual: true)
        mainWin.goToStep(3)
        mainWin.source = info
        mainWin.viewport.afterImage = afterImg
        mainWin.viewport.sourceWidth = w
        mainWin.viewport.sourceHeight = h
        mainWin.viewport.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        mainWin.viewport.fitViewport()
        // Verify screen <-> source coordinate round-trip precision
        let srcPt = NSPoint(x: 123.45, y: 210.75)
        let scrPt = mainWin.viewport.sourcePxToScreen(Double(srcPt.x), Double(srcPt.y))
        let backPt = mainWin.viewport.screenToSourcePx(scrPt)
        precondition(hypot(backPt.x - srcPt.x, backPt.y - srcPt.y) < 1e-6, "Viewport coordinate round-trip drift!")

        let m = mainWin.addUPointAt(kind: "point", cx: 0.4, cy: 0.5)
        precondition(m != nil && (mainWin.params.localMasks?.count ?? 0) == 1, "Failed to add U Point")
        mainWin.duplicateActiveUPoint()
        precondition((mainWin.params.localMasks?.count ?? 0) == 2, "Failed to duplicate U Point")
        if let id = m?.id { mainWin.removeUPoint(id: id) }
        precondition((mainWin.params.localMasks?.count ?? 0) == 1, "Failed to remove U Point")

        // The suite is compiled with -O. These checks must survive optimized builds.
        precondition(mainWin.spec.filterKeys?.count == 4)
        precondition(MotionValue.ease(0) == 0 && MotionValue.ease(1) == 1)
        let hiddenButton = DarkButton("隐藏")
        let sample = MotionValue()
        sample.move(from: 0, to: 1, in: hiddenButton)
        precondition(sample.display(1) == 1 && !MotionValue.allowed(in: hiddenButton))
        mainWin.resetManual(all: true)
        for step in 1...3 {
            mainWin.goToStep(step)
            guard let add = mainWin.addUPointAt(kind: "point", cx: 0.25, cy: 0.25) else { preconditionFailure("add") }
            mainWin.viewport.onAddUPointAt?("line", 0.40, 0.65, true)
            precondition(add.polarity == "add" && mainWin.activeMasks?.last?.polarity == "exclude")
            let key = ["", "inner", "opacity", "amount"][step]
            let first = mainWin.ensureFilter()
            mainWin.params.detail?[key] = 28
            mainWin.addFilter(copyMasks: false)
            let second = mainWin.ensureFilter()
            precondition(second.id != first.id && second.masks == nil && second.detail[key] == 28)
            mainWin.params.detail?[key] = 57
            mainWin.selectFilter(first.id)
            precondition(mainWin.params.detail?[key] == 28 && mainWin.activeMasks?.count == 2)
            mainWin.addFilter(copyMasks: true)
            let copy = mainWin.ensureFilter()
            precondition(copy.masks?.first?.id != add.id)
            copy.masks?.first?.cx = 0.77
            precondition(first.masks?.first?.cx != 0.77)
            mainWin.moveFilter(copy, by: 1)
            precondition(mainWin.stepFilters.last === copy)
            mainWin.deleteFilter(copy)
            precondition(mainWin.stepFilters.count == 2)
        }
        let settings = mainWin.params.clone().toWorkerSettings(historyIndex: -1, restoreEntry: false, displayFrame: 0, useGpu: false, maskView: 0)
        precondition(settings["localMasks"] == nil && settings["zoneMasks"] == nil && settings["boostMasks"] == nil)
        let restored = RenderParams.fromDict(settings)
        precondition(restored.filters.count == 6 && restored.filters.compactMap { $0.masks?.count }.reduce(0, +) == 6)
        precondition(restored.filters.filter { $0.selected }.count == 3)

        // New lenses have four grades. A loaded recipe keeps its model when duplicated.
        precondition(mainWin.choices["model"] == nil && mainWin.legacyOptics.isHidden)
        for model in 0...1 {
            mainWin.params.detail?["model"] = model
            mainWin.refreshControls()
            precondition(!mainWin.legacyOptics.isHidden && mainWin.sections["filterGrades"]?.isHidden == true)
            mainWin.addFilter(copyMasks: true)
            let legacyCopy = mainWin.ensureFilter()
            precondition(legacyCopy.detail["model"] == model)
            mainWin.addFilter(copyMasks: false)
            precondition(mainWin.params.detail?["model"] == 2 && mainWin.legacyOptics.isHidden)
            mainWin.selectFilter(legacyCopy.id)
            mainWin.addGentleFilter()
            precondition(mainWin.params.detail?["model"] == 2 && mainWin.params.detail?["softGentle"] == 1)
            precondition(legacyCopy.detail["model"] == model)
        }
        mainWin.debounceTimer?.invalidate()
        let spline = CurvePlotView.splinePath([[0, 0], [80, 42], [190, 150], [255, 255]])
        precondition(!spline.isEmpty, "Curve spline path empty")

        let labWin = LabWindowController(psBridge: mainWin.ps, hostSource: info, hostJobDir: job1, inputPath: nil, fromPs: false)
        labWin.window?.layoutIfNeeded()
        labWin.close()

        // Verify native SceneKit StartupIntro math, instantiation and skip lifecycle
        precondition(StartupIntroView.turns(0) == 0 && abs(StartupIntroView.turns(2.0) - 4.0) < 1e-9, "StartupIntro turns curve mismatch")
        if let brand = Theme.loadBrandIcon() {
            let intro = StartupIntroView(brandImage: brand, anchorView: mainWin.welcomeIconView, welcomeStack: mainWin.emptyHintBox, fromPhotoshop: false)
            intro.frame = NSRect(x: 0, y: 0, width: 960, height: 640)
            intro.layout()
            _ = intro.advance()
            intro.skip()
            _ = intro.advance()
        }
        mainWin.stopIntro()
        mainWin.close()
    }
    let psApp = AppPaths.findPhotoshopApp()
    print("  PASS AppKit UI, Viewport math (<1e-6), U Point CRUD, Curve spline; detected Photoshop: \(psApp?.path ?? "none")")
    print("\nALL 6 MACOS NATIVE TEST SUITES PASSED!")
}

@main
struct MacNativeTestRunner {
    static func main() async {
        do {
            try await runAllTests()
            exit(0)
        } catch {
            fputs("TEST FAILURE: \(error)\n", stderr)
            exit(1)
        }
    }
}
