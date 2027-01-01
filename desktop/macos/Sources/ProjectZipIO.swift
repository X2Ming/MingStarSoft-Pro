// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation
import Compression

// Pure-Swift ZIP reader/writer (Store + Deflate decode) 100% compatible with Windows .msf / .starsoft archives.
enum ProjectIO {
    struct Metadata: Codable {
        let w: Int
        let h: Int
        let depth: Int
        let dpi: Double?
        let screen: Bool?
        let profile: String
        let mode: String
        let input: String?
        let background: String?
    }

    static func saveAtomic(to target: URL, isCancelled: () -> Bool = { false }, write: (URL) throws -> Void) throws {
        let dest = target.standardizedFileURL
        let temp = dest.deletingLastPathComponent()
            .appendingPathComponent(dest.lastPathComponent + "." + UUID().uuidString.replacingOccurrences(of: "-", with: "") + ".part")
        defer { try? FileManager.default.removeItem(at: temp) }
        if isCancelled() { throw CancellationError() }
        try write(temp)
        if isCancelled() { throw CancellationError() }
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) {
            _ = try fm.replaceItemAt(dest, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: dest)
        }
    }

    static func guardOutput(target: URL, source: SourceInfo) throws {
        let tgt = target.standardizedFileURL.path
        for raw in [source.inputPath, source.backgroundPath, source.projectPath].compactMap({ $0 }) {
            let p = URL(fileURLWithPath: raw).standardizedFileURL.path
            if p == tgt {
                throw StarSoftError("请另选输出文件名，保留原始输入和工程。")
            }
        }
    }

    private static func readMetadata(dir: URL) throws -> Metadata {
        let data = try Data(contentsOf: dir.appendingPathComponent("source.json"))
        let m = try JSONDecoder().decode(Metadata.self, from: data)
        guard m.w >= 1, m.h >= 1, m.w <= 65535, m.h <= 65535,
              Int64(m.w) * Int64(m.h) <= 320_000_000,
              (m.depth == 8 || m.depth == 16),
              (m.mode == "pair" || m.mode == "stars" || m.mode == "photo"),
              !(m.mode != "stars" && (m.screen ?? false)),
              !m.profile.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw StarSoftError("无效的工程尺寸、位深或图层模式。")
        }
        return m
    }

    private static func bandSpecs(_ m: Metadata) -> [(String, Int64)] {
        var list: [(String, Int64)] = []
        for y in stride(from: 0, to: m.h, by: 256) {
            let len = Int64(m.w) * Int64(min(256, m.h - y)) * 6
            list.append(("in-\(y).bin", len))
            if m.mode != "photo" { list.append(("bg-\(y).bin", len)) }
        }
        return list
    }

    static func save(dir: URL, destination: URL, isCancelled: () -> Bool) throws {
        let m = try readMetadata(dir: dir)
        var entries: [(String, URL, Int64)] = [
            ("source.json", dir.appendingPathComponent("source.json"), 0),
            ("history.json", dir.appendingPathComponent("history.json"), 0)
        ]
        let iccURL = dir.appendingPathComponent("icc.bin")
        if FileManager.default.fileExists(atPath: iccURL.path) {
            entries.append(("icc.bin", iccURL, 0))
        }
        for (name, len) in bandSpecs(m) {
            entries.append((name, dir.appendingPathComponent(name), len))
        }
        try saveAtomic(to: destination, isCancelled: isCancelled) { tmpURL in
            try ZipStore.writeArchive(to: tmpURL, entries: entries, isCancelled: isCancelled)
        }
    }

    static func open(dir: URL, path: URL, isCancelled: () -> Bool) throws -> SourceInfo {
        let archive = try ZipStore.openArchive(at: path)
        defer { archive.close() }
        try archive.extract(name: "source.json", to: dir, limit: 65536, exact: false, isCancelled: isCancelled)
        let m = try readMetadata(dir: dir)
        try archive.extract(name: "history.json", to: dir, limit: 16_777_216, exact: false, isCancelled: isCancelled)
        _ = try HistoryList.load(dir: dir)

        var icc: Data? = nil
        if archive.hasEntry("icc.bin") {
            try archive.extract(name: "icc.bin", to: dir, limit: 16_777_216, exact: false, isCancelled: isCancelled)
            let d = try Data(contentsOf: dir.appendingPathComponent("icc.bin"))
            try ColorManager.validateICC(d)
            icc = d
        } else if m.profile.caseInsensitiveCompare("sRGB IEC61966-2.1") == .orderedSame {
            icc = ColorManager.findProfile(named: m.profile)
        }
        for (name, len) in bandSpecs(m) {
            try archive.extract(name: name, to: dir, limit: len, exact: true, isCancelled: isCancelled)
        }

        let info = SourceInfo()
        info.projectPath = path.path
        info.docName = path.deletingPathExtension().lastPathComponent
        info.width = m.w
        info.height = m.h
        info.mode = m.mode
        info.depth = m.depth
        info.screen = m.screen ?? false
        info.profile = m.profile
        info.inputName = m.input ?? ""
        info.backgroundName = m.background ?? ""
        info.dpi = (m.dpi ?? 300) > 0 ? (m.dpi ?? 300) : 300
        info.iccBytes = icc
        return info
    }
}

// MARK: - Minimal Self-Contained ZIP Reader/Writer (Supports ZIP64 offsets > 4GB for 300MP projects too!)

private final class ZipStore {
    static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func updateCRC(_ crc: UInt32, data: Data) -> UInt32 {
        var c = crc
        data.withUnsafeBytes { raw in
            for b in raw {
                c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
            }
        }
        return c
    }

    struct CDRecord {
        let name: String
        let method: UInt16
        let crc: UInt32
        let compressedSize: UInt64
        let uncompressedSize: UInt64
        let localHeaderOffset: UInt64
    }

    private let fh: FileHandle
    private let records: [String: CDRecord]

    private init(fh: FileHandle, records: [String: CDRecord]) {
        self.fh = fh
        self.records = records
    }

    func close() { try? fh.close() }
    func hasEntry(_ name: String) -> Bool { records[name] != nil }

    static func writeArchive(to url: URL, entries: [(String, URL, Int64)], isCancelled: () -> Bool) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }

        struct Written {
            let nameData: Data
            let crc: UInt32
            let size: UInt64
            let offset: UInt64
        }
        var written: [Written] = []
        let chunkSize = 256 * 1024

        for (name, srcURL, expectedLen) in entries {
            if isCancelled() { throw CancellationError() }
            let attrs = try FileManager.default.attributesOfItem(atPath: srcURL.path)
            let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? -1
            if expectedLen > 0 && fileSize != expectedLen {
                throw StarSoftError("工程源数据不完整：\(name)")
            }
            guard fileSize >= 0 else { throw StarSoftError("工程源数据缺失：\(name)") }
            let sizeU64 = UInt64(fileSize)
            let nameData = Data(name.utf8)
            let offset = try out.offset()

            // First compute CRC by streaming file
            let inFH = try FileHandle(forReadingFrom: srcURL)
            var crc: UInt32 = 0xFFFFFFFF
            while true {
                if isCancelled() { try? inFH.close(); throw CancellationError() }
                guard let chunk = try inFH.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                crc = updateCRC(crc, data: chunk)
            }
            crc ^= 0xFFFFFFFF

            let needZip64 = sizeU64 >= 0xFFFFFFFF || offset >= 0xFFFFFFFF
            var extra = Data()
            if needZip64 {
                appendLE16(&extra, 0x0001) // ZIP64 extra field
                appendLE16(&extra, 16)
                appendLE64(&extra, sizeU64)
                appendLE64(&extra, sizeU64)
            }

            var lfh = Data()
            appendLE32(&lfh, 0x04034B50)
            appendLE16(&lfh, needZip64 ? 45 : 20)
            appendLE16(&lfh, 0x0800) // UTF-8
            appendLE16(&lfh, 0)      // Store
            appendLE16(&lfh, 0)
            appendLE16(&lfh, 0)
            appendLE32(&lfh, crc)
            appendLE32(&lfh, needZip64 ? 0xFFFFFFFF : UInt32(sizeU64))
            appendLE32(&lfh, needZip64 ? 0xFFFFFFFF : UInt32(sizeU64))
            appendLE16(&lfh, UInt16(nameData.count))
            appendLE16(&lfh, UInt16(extra.count))
            lfh.append(nameData)
            lfh.append(extra)
            try out.write(contentsOf: lfh)

            try inFH.seek(toOffset: 0)
            while true {
                if isCancelled() { try? inFH.close(); throw CancellationError() }
                guard let chunk = try inFH.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                try out.write(contentsOf: chunk)
            }
            try inFH.close()
            written.append(Written(nameData: nameData, crc: crc, size: sizeU64, offset: offset))
        }

        let cdOffset = try out.offset()
        var cd = Data()
        for w in written {
            let needZ64 = w.size >= 0xFFFFFFFF || w.offset >= 0xFFFFFFFF
            var extra = Data()
            if needZ64 {
                appendLE16(&extra, 0x0001)
                appendLE16(&extra, 24)
                appendLE64(&extra, w.size)
                appendLE64(&extra, w.size)
                appendLE64(&extra, w.offset)
            }
            appendLE32(&cd, 0x02014B50)
            appendLE16(&cd, needZ64 ? 45 : 20)
            appendLE16(&cd, needZ64 ? 45 : 20)
            appendLE16(&cd, 0x0800)
            appendLE16(&cd, 0)
            appendLE16(&cd, 0)
            appendLE16(&cd, 0)
            appendLE32(&cd, w.crc)
            appendLE32(&cd, needZ64 ? 0xFFFFFFFF : UInt32(w.size))
            appendLE32(&cd, needZ64 ? 0xFFFFFFFF : UInt32(w.size))
            appendLE16(&cd, UInt16(w.nameData.count))
            appendLE16(&cd, UInt16(extra.count))
            appendLE16(&cd, 0)
            appendLE16(&cd, 0)
            appendLE16(&cd, 0)
            appendLE32(&cd, 0)
            appendLE32(&cd, needZ64 ? 0xFFFFFFFF : UInt32(w.offset))
            cd.append(w.nameData)
            cd.append(extra)
        }
        try out.write(contentsOf: cd)
        let cdSize = UInt64(cd.count)

        let needEOCD64 = cdOffset >= 0xFFFFFFFF || cdSize >= 0xFFFFFFFF || written.count >= 0xFFFF
        if needEOCD64 {
            let z64Off = try out.offset()
            var z64 = Data()
            appendLE32(&z64, 0x06064B50)
            appendLE64(&z64, 44)
            appendLE16(&z64, 45)
            appendLE16(&z64, 45)
            appendLE32(&z64, 0)
            appendLE32(&z64, 0)
            appendLE64(&z64, UInt64(written.count))
            appendLE64(&z64, UInt64(written.count))
            appendLE64(&z64, cdSize)
            appendLE64(&z64, cdOffset)
            // ZIP64 locator
            appendLE32(&z64, 0x07064B50)
            appendLE32(&z64, 0)
            appendLE64(&z64, z64Off)
            appendLE32(&z64, 1)
            try out.write(contentsOf: z64)
        }

        var eocd = Data()
        appendLE32(&eocd, 0x06054B50)
        appendLE16(&eocd, 0)
        appendLE16(&eocd, 0)
        appendLE16(&eocd, needEOCD64 ? 0xFFFF : UInt16(written.count))
        appendLE16(&eocd, needEOCD64 ? 0xFFFF : UInt16(written.count))
        appendLE32(&eocd, needEOCD64 ? 0xFFFFFFFF : UInt32(cdSize))
        appendLE32(&eocd, needEOCD64 ? 0xFFFFFFFF : UInt32(cdOffset))
        appendLE16(&eocd, 0)
        try out.write(contentsOf: eocd)
        try out.synchronize()
    }

    static func openArchive(at url: URL) throws -> ZipStore {
        let fh = try FileHandle(forReadingFrom: url)
        do {
            let fileLen = try fh.seekToEnd()
            guard fileLen >= 22 else { throw StarSoftError("无效的 .msf / .starsoft 工程文件。") }
            let tailLen = min(fileLen, 65557)
            try fh.seek(toOffset: fileLen - tailLen)
            guard let tail = try fh.read(upToCount: Int(tailLen)), tail.count >= 22 else {
                throw StarSoftError("无法读取工程目录。")
            }
            var eocdPos = -1
            for i in stride(from: tail.count - 22, through: 0, by: -1) {
                if readLE32(tail, i) == 0x06054B50 { eocdPos = i; break }
            }
            guard eocdPos >= 0 else { throw StarSoftError("工程文件损坏（找不到 ZIP 尾部）。") }

            var cdSize = UInt64(readLE32(tail, eocdPos + 12))
            var cdOffset = UInt64(readLE32(tail, eocdPos + 16))
            var totalEntries = UInt64(readLE16(tail, eocdPos + 10))

            // Check for ZIP64 locator immediately before EOCD
            if eocdPos >= 20 && readLE32(tail, eocdPos - 20) == 0x07064B50 {
                let z64Off = readLE64(tail, eocdPos - 12)
                try fh.seek(toOffset: z64Off)
                if let z64 = try fh.read(upToCount: 56), z64.count == 56, readLE32(z64, 0) == 0x06064B50 {
                    totalEntries = readLE64(z64, 32)
                    cdSize = readLE64(z64, 40)
                    cdOffset = readLE64(z64, 48)
                }
            }

            guard cdSize <= 64 * 1024 * 1024 else { throw StarSoftError("工程目录过大。") }
            try fh.seek(toOffset: cdOffset)
            guard let cd = try fh.read(upToCount: Int(cdSize)), UInt64(cd.count) == cdSize else {
                throw StarSoftError("工程目录不完整。")
            }

            var map: [String: CDRecord] = [:]
            var pos = 0
            for _ in 0..<totalEntries {
                guard pos + 46 <= cd.count, readLE32(cd, pos) == 0x02014B50 else { break }
                let method = readLE16(cd, pos + 10)
                let crc = readLE32(cd, pos + 16)
                var compSize = UInt64(readLE32(cd, pos + 20))
                var uncompSize = UInt64(readLE32(cd, pos + 24))
                let nameLen = Int(readLE16(cd, pos + 28))
                let extraLen = Int(readLE16(cd, pos + 30))
                let commentLen = Int(readLE16(cd, pos + 32))
                var lfhOffset = UInt64(readLE32(cd, pos + 42))
                guard pos + 46 + nameLen + extraLen + commentLen <= cd.count else { break }
                let name = String(data: cd.subdata(in: (pos + 46)..<(pos + 46 + nameLen)), encoding: .utf8) ?? ""
                // Parse ZIP64 extra field if needed
                if extraLen >= 4 {
                    var ep = pos + 46 + nameLen
                    let eEnd = ep + extraLen
                    while ep + 4 <= eEnd {
                        let eid = readLE16(cd, ep)
                        let esz = Int(readLE16(cd, ep + 2))
                        ep += 4
                        if eid == 0x0001 && ep + esz <= eEnd {
                            var zp = ep
                            if uncompSize == 0xFFFFFFFF && zp + 8 <= ep + esz { uncompSize = readLE64(cd, zp); zp += 8 }
                            if compSize == 0xFFFFFFFF && zp + 8 <= ep + esz { compSize = readLE64(cd, zp); zp += 8 }
                            if lfhOffset == 0xFFFFFFFF && zp + 8 <= ep + esz { lfhOffset = readLE64(cd, zp) }
                        }
                        ep += esz
                    }
                }
                map[name] = CDRecord(name: name, method: method, crc: crc, compressedSize: compSize, uncompressedSize: uncompSize, localHeaderOffset: lfhOffset)
                pos += 46 + nameLen + extraLen + commentLen
            }
            return ZipStore(fh: fh, records: map)
        } catch {
            try? fh.close()
            throw error
        }
    }

    func extract(name: String, to dir: URL, limit: Int64, exact: Bool, isCancelled: () -> Bool) throws {
        if isCancelled() { throw CancellationError() }
        guard let rec = records[name] else {
            throw StarSoftError("工程数据缺失：\(name)")
        }
        guard rec.uncompressedSize >= 1,
              Int64(rec.uncompressedSize) <= limit,
              (!exact || Int64(rec.uncompressedSize) == limit) else {
            throw StarSoftError("工程数据缺失或尺寸错误 \(name)")
        }
        try fh.seek(toOffset: rec.localHeaderOffset)
        guard let lfh = try fh.read(upToCount: 30), lfh.count == 30, Self.readLE32(lfh, 0) == 0x04034B50 else {
            throw StarSoftError("工程条目头损坏：\(name)")
        }
        let nLen = UInt64(Self.readLE16(lfh, 26))
        let eLen = UInt64(Self.readLE16(lfh, 28))
        try fh.seek(toOffset: rec.localHeaderOffset + 30 + nLen + eLen)

        let outURL = dir.appendingPathComponent(name)
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        let outFH = try FileHandle(forWritingTo: outURL)
        defer { try? outFH.close() }

        if rec.method == 0 {
            var remaining = rec.uncompressedSize
            var crc: UInt32 = 0xFFFFFFFF
            while remaining > 0 {
                if isCancelled() { throw CancellationError() }
                let toRead = Int(min(remaining, 256 * 1024))
                guard let chunk = try fh.read(upToCount: toRead), !chunk.isEmpty else {
                    throw StarSoftError("工程数据被截断：\(name)")
                }
                crc = Self.updateCRC(crc, data: chunk)
                try outFH.write(contentsOf: chunk)
                remaining -= UInt64(chunk.count)
            }
            guard (crc ^ 0xFFFFFFFF) == rec.crc else {
                throw StarSoftError("工程数据校验失败：\(name)")
            }
        } else if rec.method == 8 {
            // Deflate support (in case an archive was saved compressed)
            guard rec.compressedSize <= 64 * 1024 * 1024,
                  let compressed = try fh.read(upToCount: Int(rec.compressedSize)),
                  UInt64(compressed.count) == rec.compressedSize else {
                throw StarSoftError("工程压缩条目读取失败：\(name)")
            }
            let outLen = Int(rec.uncompressedSize)
            var dst = Data(count: outLen)
            let decodedLen = compressed.withUnsafeBytes { srcRaw -> Int in
                dst.withUnsafeMutableBytes { dstRaw -> Int in
                    guard let sp = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let dp = dstRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                    return compression_decode_buffer(dp, outLen, sp, compressed.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard decodedLen == outLen else { throw StarSoftError("工程解压失败：\(name)") }
            let crc = Self.updateCRC(0xFFFFFFFF, data: dst) ^ 0xFFFFFFFF
            guard crc == rec.crc else { throw StarSoftError("工程数据校验失败：\(name)") }
            try outFH.write(contentsOf: dst)
        } else {
            throw StarSoftError("不支持的 ZIP 压缩方式：\(rec.method)")
        }
    }

    private static func appendLE16(_ d: inout Data, _ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    private static func appendLE32(_ d: inout Data, _ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    private static func appendLE64(_ d: inout Data, _ v: UInt64) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    private static func readLE16(_ d: Data, _ o: Int) -> UInt16 { UInt16(d[o]) | (UInt16(d[o + 1]) << 8) }
    private static func readLE32(_ d: Data, _ o: Int) -> UInt32 {
        UInt32(d[o]) | (UInt32(d[o + 1]) << 8) | (UInt32(d[o + 2]) << 16) | (UInt32(d[o + 3]) << 24)
    }
    private static func readLE64(_ d: Data, _ o: Int) -> UInt64 {
        UInt64(readLE32(d, o)) | (UInt64(readLE32(d, o + 4)) << 32)
    }
}
