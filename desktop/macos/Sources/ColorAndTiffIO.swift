// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation
import CoreGraphics
import ImageIO

enum ColorManager {
    static func validateICC(_ data: Data) throws {
        guard data.count >= 132 else { throw StarSoftError("仅支持有效的 RGB ICC 配置。") }
        let space = String(data: data.subdata(in: 16..<20), encoding: .ascii)
        let sig = String(data: data.subdata(in: 36..<40), encoding: .ascii)
        guard space == "RGB ", sig == "acsp" else {
            throw StarSoftError("仅支持有效的 RGB ICC 配置。")
        }
    }

    static func parseICCDescription(_ data: Data) -> String? {
        guard data.count >= 132 else { return nil }
        func readBE32(_ off: Int) -> Int {
            guard off >= 0, off + 4 <= data.count else { return 0 }
            return (Int(data[off]) << 24) | (Int(data[off + 1]) << 16) | (Int(data[off + 2]) << 8) | Int(data[off + 3])
        }
        let tagCount = readBE32(128)
        guard tagCount > 0, tagCount <= 200 else { return nil }
        for i in 0..<tagCount {
            let off = 132 + i * 12
            guard off + 12 <= data.count else { break }
            let sig = String(data: data.subdata(in: off..<(off + 4)), encoding: .ascii)
            if sig != "desc" { continue }
            let dOff = readBE32(off + 4)
            let dLen = readBE32(off + 8)
            guard dOff >= 0, dOff + 12 <= data.count, dLen >= 12 else { continue }
            let dtype = String(data: data.subdata(in: dOff..<(dOff + 4)), encoding: .ascii)
            if dtype == "desc" {
                let slen = readBE32(dOff + 8)
                if slen > 1, dOff + 12 + slen <= data.count {
                    let s = String(data: data.subdata(in: (dOff + 12)..<(dOff + 12 + slen - 1)), encoding: .ascii)
                    return s?.trimmingCharacters(in: CharacterSet(charactersIn: "\0 "))
                }
            } else if dtype == "mluc", dOff + 28 <= data.count {
                let recCount = readBE32(dOff + 8)
                if recCount >= 1 {
                    let sLen = readBE32(dOff + 20)
                    let sOff = readBE32(dOff + 24)
                    if sLen > 0, dOff + sOff + sLen <= data.count {
                        let s = String(data: data.subdata(in: (dOff + sOff)..<(dOff + sOff + sLen)), encoding: .utf16BigEndian)
                        return s?.trimmingCharacters(in: CharacterSet(charactersIn: "\0 "))
                    }
                }
            }
        }
        return nil
    }

    static func findProfile(named name: String) -> Data? {
        let fm = FileManager.default
        let roots = [
            "/System/Library/ColorSync/Profiles",
            "/Library/ColorSync/Profiles",
            NSHomeDirectory() + "/Library/ColorSync/Profiles",
            "/Library/Application Support/Adobe/Color/Profiles/Recommended",
            "/Library/Application Support/Adobe/Color/Profiles"
        ]
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items {
                let ext = (item as NSString).pathExtension.lowercased()
                if ext != "icc" && ext != "icm" { continue }
                let full = (root as NSString).appendingPathComponent(item)
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: full)) else { continue }
                if (try? validateICC(data)) == nil { continue }
                if let desc = parseICCDescription(data),
                   desc.caseInsensitiveCompare(name) == .orderedSame {
                    return data
                }
            }
        }
        // Built-in ColorSync fallback for sRGB / Display P3 / Adobe RGB
        if name.caseInsensitiveCompare("sRGB IEC61966-2.1") == .orderedSame || name.lowercased().contains("srgb") {
            if let cs = CGColorSpace(name: CGColorSpace.sRGB), let icc = cs.copyICCData() as Data? {
                return icc
            }
        }
        if name.lowercased().contains("display p3") {
            if let cs = CGColorSpace(name: CGColorSpace.displayP3), let icc = cs.copyICCData() as Data? {
                return icc
            }
        }
        if name.lowercased().contains("adobe rgb") {
            if let cs = CGColorSpace(name: CGColorSpace.adobeRGB1998), let icc = cs.copyICCData() as Data? {
                return icc
            }
        }
        return nil
    }

    static func displayCGImage(dir: URL, filename: String, source: SourceInfo, width: Int, height: Int) throws -> CGImage {
        // The worker patches after.rgb in place. Only map immutable snapshots.
        let options: Data.ReadingOptions = filename == "after.rgb" ? [] : [.mappedIfSafe]
        let rgb = try Data(contentsOf: dir.appendingPathComponent(filename), options: options)
        return try makeDisplayCGImage(rgb: rgb, source: source, width: width, height: height)
    }

    static func makeDisplayCGImage(rgb: Data, source: SourceInfo, width: Int, height: Int) throws -> CGImage {
        guard rgb.count == width * height * 3 else {
            throw StarSoftError("预览像素长度不符（\(rgb.count) != \(width * height * 3)）。")
        }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let srcSpace: CGColorSpace
        if let icc = source.iccBytes, source.profile != "sRGB IEC61966-2.1",
           let custom = CGColorSpace(iccData: icc as CFData) {
            srcSpace = custom
        } else {
            srcSpace = srgb
        }
        // Use the packed RGB24 plane directly. Avoid allocating and filling
        // a second, full-size RGBA buffer for each comparison frame.
        guard let provider = CGDataProvider(data: rgb as CFData),
              let img = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 24,
                bytesPerRow: width * 3,
                space: srcSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .relativeColorimetric
              ) else {
            throw StarSoftError("创建预览位图失败。")
        }
        if srcSpace == srgb { return img }
        // ColorSync convert to sRGB once so viewport display matches ICC faithfully
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return img }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? img
    }

    static func makeGrayCGImage(gray: Data, width: Int, height: Int) -> CGImage? {
        guard gray.count == width * height else { return nil }
        let cs = CGColorSpaceCreateDeviceGray()
        guard let provider = CGDataProvider(data: gray as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: cs,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    static func cropCGImage(_ image: CGImage, rect: CGRect) -> CGImage? {
        image.cropping(to: rect)
    }
}

// MARK: - 8/16-bit RGB TIFF Banded IO (Zero color mutation, exact little-endian uint16 RGB)

enum TiffIO {
    static let bandSize = 256

    struct DecodedMeta {
        let width: Int
        let height: Int
        let depth: Int
        let dpi: Double
        let iccBytes: Data?
        let profileName: String?
    }

    static func loadTiffPairToJob(
        firstPath: String,
        bgPath: String,
        photo: Bool = false,
        firstIsStars: Bool,
        screenMode: Bool,
        jobDir: URL,
        isCancelled: () -> Bool,
        progress: (Int, String) -> Void
    ) throws -> SourceInfo {
        progress(2, "读取输入 TIFF 文件")
        let m1 = try writeBandsFromTiff(
            path: firstPath, jobDir: jobDir, prefix: "in",
            isCancelled: isCancelled,
            pct: { p in progress(2 + p * 35 / 100, "读取第一张 TIFF") }
        )
        let m2: DecodedMeta
        if photo {
            m2 = m1
        } else {
            m2 = try writeBandsFromTiff(
                path: bgPath, jobDir: jobDir, prefix: "bg",
                isCancelled: isCancelled,
                pct: { p in progress(38 + p * 35 / 100, "读取去星背景 TIFF") }
            )
        }
        guard m1.width == m2.width && m1.height == m2.height else {
            throw StarSoftError("两张 TIFF 尺寸不一致：\(m1.width)×\(m1.height) vs \(m2.width)×\(m2.height)。")
        }
        guard m1.width <= 65535 && m1.height <= 65535 && Int64(m1.width) * Int64(m1.height) <= 320_000_000 else {
            throw StarSoftError("支持最多 3.2 亿像素，单边上限 65535 像素。")
        }
        if (m1.iccBytes == nil) != (m2.iccBytes == nil) || (m1.iccBytes != nil && m1.iccBytes != m2.iccBytes) {
            throw StarSoftError("两张 TIFF 的 ICC 配置不同，请先在 PS 中将两张都转换为同一 RGB 配置并嵌入配置文件。")
        }
        let profile: String
        if m1.iccBytes == nil {
            profile = "sRGB IEC61966-2.1"
        } else {
            guard let name = m1.profileName ?? m2.profileName, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw StarSoftError("无法识别 TIFF 的 ICC 配置名称。")
            }
            profile = name
        }
        let icc = m1.iccBytes ?? ColorManager.findProfile(named: profile)
        if let icc = icc {
            try ColorManager.validateICC(icc)
            try icc.write(to: jobDir.appendingPathComponent("icc.bin"), options: .atomic)
        }

        let info = SourceInfo()
        info.fromPhotoshop = false
        info.inputPath = firstPath
        info.backgroundPath = photo ? nil : bgPath
        info.assumedSrgb = (m1.iccBytes == nil)
        info.docName = URL(fileURLWithPath: firstPath).deletingPathExtension().lastPathComponent
        info.width = m1.width
        info.height = m1.height
        info.depth = max(m1.depth, m2.depth)
        info.profile = profile
        info.mode = photo ? "photo" : (firstIsStars ? "stars" : "pair")
        info.screen = firstIsStars && screenMode
        info.inputName = URL(fileURLWithPath: firstPath).lastPathComponent
        info.backgroundName = photo ? "" : URL(fileURLWithPath: bgPath).lastPathComponent
        info.dpi = m1.dpi > 1 ? m1.dpi : 300
        info.iccBytes = icc

        let meta: [String: Any] = [
            "w": info.width, "h": info.height, "mode": info.mode, "screen": info.screen,
            "profile": info.profile, "depth": info.depth, "dpi": Int(round(info.dpi)),
            "input": info.inputName, "background": info.backgroundName
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: meta)
        try jsonData.write(to: jobDir.appendingPathComponent("source.json"), options: .atomic)
        progress(75, "TIFF 数据已就绪")
        return info
    }

    static func readLab(
        filename: String,
        dir: URL,
        isCancelled: () -> Bool,
        progress: (Int) -> Void
    ) throws -> SourceInfo {
        let m = try writeBandsFromTiff(
            path: filename, jobDir: dir, prefix: "lab-src",
            isCancelled: isCancelled, pct: progress
        )
        guard m.width >= 8 && m.height >= 8 else {
            throw StarSoftError("Lab 处理的最小图像为 8 × 8 像素。")
        }
        let assumed = (m.iccBytes == nil)
        let name = assumed ? "sRGB IEC61966-2.1" : (m.profileName ?? "")
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw StarSoftError("无法识别 TIFF 的色彩配置。")
        }
        let icc = assumed ? ColorManager.findProfile(named: name) : m.iccBytes
        if let icc = icc {
            try ColorManager.validateICC(icc)
            try icc.write(to: dir.appendingPathComponent("icc.bin"), options: .atomic)
        }
        let info = SourceInfo()
        info.width = m.width
        info.height = m.height
        info.depth = m.depth
        info.dpi = m.dpi
        info.profile = name
        info.iccBytes = icc
        info.inputName = URL(fileURLWithPath: filename).lastPathComponent
        info.docName = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        info.inputPath = filename
        info.assumedSrgb = assumed

        let meta: [String: Any] = [
            "w": m.width, "h": m.height, "depth": m.depth, "dpi": m.dpi,
            "profile": name, "input": info.inputName
        ]
        try JSONSerialization.data(withJSONObject: meta).write(to: dir.appendingPathComponent("lab-source.json"), options: .atomic)
        return info
    }

    static func writeBandsFromTiff(
        path: String,
        jobDir: URL,
        prefix: String,
        isCancelled: () -> Bool,
        pct: (Int) -> Void
    ) throws -> DecodedMeta {
        let url = URL(fileURLWithPath: path)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw StarSoftError("无法打开图像文件：\(url.lastPathComponent)")
        }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let dpiX = (props?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 300.0
        let opts: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldAllowFloat: false
        ]
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, opts as CFDictionary) else {
            throw StarSoftError("无法解码 TIFF 图像：\(url.lastPathComponent)")
        }
        let width = img.width
        let height = img.height
        guard width > 0, height > 0, width <= 65535, height <= 65535,
              Int64(width) * Int64(height) <= 320_000_000 else {
            throw StarSoftError("支持最多 3.2 亿像素，单边上限 65535 像素。")
        }

        // Check free disk space for primary input
        if prefix == "in" || prefix == "lab-src" {
            let needed = Int64(width) * Int64(height) * 18 + 1_073_741_824
            if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: jobDir.path),
               let free = attrs[.systemFreeSize] as? NSNumber,
               free.int64Value < needed {
                let gb = Int(ceil(Double(needed) / 1_073_741_824.0))
                throw StarSoftError("临时盘空间不足，请预留 \(gb) GB，或在「性能与临时目录」更换暂存位置。")
            }
        }

        guard let cs = img.colorSpace, cs.model == .rgb else {
            throw StarSoftError("请提供 8 或 16 位 RGB 平面 TIFF，不支持灰度或 CMYK。")
        }
        let bpc = img.bitsPerComponent
        guard bpc == 8 || bpc == 16 else {
            throw StarSoftError("请提供 8 或 16 位整型 RGB TIFF（暂不支持 \(bpc) 位）。")
        }
        let isFloat = img.bitmapInfo.contains(.floatComponents)
        if isFloat {
            throw StarSoftError("请提供 8 或 16 位整型 RGB TIFF（不支持浮点 TIFF）。")
        }

        // Detect embedded ICC profile directly from file or CGColorSpace
        var iccBytes: Data? = nil
        var profileName: String? = nil
        if let rawIcc = extractRawTiffIcc(url: url) {
            iccBytes = rawIcc
            profileName = ColorManager.parseICCDescription(rawIcc)
        } else if let profName = props?[kCGImagePropertyProfileName] as? String,
                  !profName.isEmpty,
                  let data = cs.copyICCData() as Data? {
            iccBytes = data
            profileName = ColorManager.parseICCDescription(data) ?? profName
        }

        let bpp = img.bitsPerPixel
        let channels = bpp / bpc
        guard channels == 3 || channels == 4 else {
            throw StarSoftError("请提供 8 或 16 位 RGB 平面 TIFF，不含透明通道。")
        }
        let alphaInfo = img.alphaInfo
        let hasAlpha = (alphaInfo == .first || alphaInfo == .last || alphaInfo == .premultipliedFirst || alphaInfo == .premultipliedLast)
        let alphaFirst = (alphaInfo == .first || alphaInfo == .premultipliedFirst || alphaInfo == .noneSkipFirst)
        let bigEndian16 = img.bitmapInfo.contains(.byteOrder16Big)
        let bytesPerRow = img.bytesPerRow

        guard let rawData = img.dataProvider?.data as Data? else {
            throw StarSoftError("读取图像像素数据失败。")
        }

        let strideOut = width * 6
        var bandBuf = Data(count: strideOut * bandSize)

        try rawData.withUnsafeBytes { srcPtr in
            let srcBytes = srcPtr.bindMemory(to: UInt8.self)
            for y0 in stride(from: 0, to: height, by: bandSize) {
                if isCancelled() { throw CancellationError() }
                let bh = min(bandSize, height - y0)
                let byteLen = strideOut * bh
                try bandBuf.withUnsafeMutableBytes { dstPtr in
                    let dst = dstPtr.bindMemory(to: UInt16.self)
                    for row in 0..<bh {
                        let sy = y0 + row
                        let rowBase = sy * bytesPerRow
                        let dstRowBase = row * width * 3
                        if bpc == 16 {
                            for x in 0..<width {
                                let p = rowBase + x * channels * 2
                                func readU16(_ cIdx: Int) -> UInt16 {
                                    let off = p + cIdx * 2
                                    let b0 = UInt16(srcBytes[off])
                                    let b1 = UInt16(srcBytes[off + 1])
                                    return bigEndian16 ? ((b0 << 8) | b1) : (b0 | (b1 << 8))
                                }
                                let r, g, b: UInt16
                                if channels == 3 {
                                    r = readU16(0); g = readU16(1); b = readU16(2)
                                } else if alphaFirst {
                                    if hasAlpha && readU16(0) != 65535 {
                                        throw StarSoftError("请提供 8 或 16 位 RGB 平面 TIFF，不含透明通道。")
                                    }
                                    r = readU16(1); g = readU16(2); b = readU16(3)
                                } else {
                                    if hasAlpha && readU16(3) != 65535 {
                                        throw StarSoftError("请提供 8 或 16 位 RGB 平面 TIFF，不含透明通道。")
                                    }
                                    r = readU16(0); g = readU16(1); b = readU16(2)
                                }
                                let di = dstRowBase + x * 3
                                dst[di] = r.littleEndian
                                dst[di + 1] = g.littleEndian
                                dst[di + 2] = b.littleEndian
                            }
                        } else {
                            // 8-bit -> full-range 16-bit (* 257)
                            for x in 0..<width {
                                let p = rowBase + x * channels
                                let r8, g8, b8: UInt8
                                if channels == 3 {
                                    r8 = srcBytes[p]; g8 = srcBytes[p + 1]; b8 = srcBytes[p + 2]
                                } else if alphaFirst {
                                    if hasAlpha && srcBytes[p] != 255 {
                                        throw StarSoftError("请提供 8 或 16 位 RGB 平面 TIFF，不含透明通道。")
                                    }
                                    r8 = srcBytes[p + 1]; g8 = srcBytes[p + 2]; b8 = srcBytes[p + 3]
                                } else {
                                    if hasAlpha && srcBytes[p + 3] != 255 {
                                        throw StarSoftError("请提供 8 或 16 位 RGB 平面 TIFF，不含透明通道。")
                                    }
                                    r8 = srcBytes[p]; g8 = srcBytes[p + 1]; b8 = srcBytes[p + 2]
                                }
                                let di = dstRowBase + x * 3
                                dst[di] = (UInt16(r8) * 257).littleEndian
                                dst[di + 1] = (UInt16(g8) * 257).littleEndian
                                dst[di + 2] = (UInt16(b8) * 257).littleEndian
                            }
                        }
                    }
                }
                let outURL = jobDir.appendingPathComponent("\(prefix)-\(y0).bin")
                try bandBuf.subdata(in: 0..<byteLen).write(to: outURL)
                pct((y0 + bh) * 100 / height)
            }
        }

        return DecodedMeta(width: width, height: height, depth: bpc, dpi: dpiX > 1 ? dpiX : 300, iccBytes: iccBytes, profileName: profileName)
    }

    // Parse TIFF IFD tag 34675 (ICC Profile) directly so we distinguish truly embedded vs untagged TIFFs
    private static func extractRawTiffIcc(url: URL) -> Data? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        guard let hdr = try? fh.read(upToCount: 8), hdr.count == 8 else { return nil }
        let le: Bool
        if hdr[0] == 0x49 && hdr[1] == 0x49 { le = true }
        else if hdr[0] == 0x4D && hdr[1] == 0x4D { le = false }
        else { return nil }
        func u16(_ d: Data, _ o: Int) -> UInt16 {
            le ? (UInt16(d[o]) | (UInt16(d[o + 1]) << 8)) : ((UInt16(d[o]) << 8) | UInt16(d[o + 1]))
        }
        func u32(_ d: Data, _ o: Int) -> UInt32 {
            if le {
                return UInt32(d[o]) | (UInt32(d[o + 1]) << 8) | (UInt32(d[o + 2]) << 16) | (UInt32(d[o + 3]) << 24)
            } else {
                return (UInt32(d[o]) << 24) | (UInt32(d[o + 1]) << 16) | (UInt32(d[o + 2]) << 8) | UInt32(d[o + 3])
            }
        }
        let magic = u16(hdr, 2)
        guard magic == 42 else { return nil }
        let ifdOff = UInt64(u32(hdr, 4))
        guard (try? fh.seek(toOffset: ifdOff)) != nil,
              let countData = try? fh.read(upToCount: 2), countData.count == 2 else { return nil }
        let count = Int(u16(countData, 0))
        guard count > 0 && count < 512,
              let entries = try? fh.read(upToCount: count * 12), entries.count == count * 12 else { return nil }
        for i in 0..<count {
            let off = i * 12
            let tag = u16(entries, off)
            if tag == 34675 {
                let len = Int(u32(entries, off + 4))
                let valOff = UInt64(u32(entries, off + 8))
                guard len >= 132 && len <= 16_777_216 else { return nil }
                guard (try? fh.seek(toOffset: valOff)) != nil,
                      let icc = try? fh.read(upToCount: len), icc.count == len else { return nil }
                return icc
            }
        }
        return nil
    }

    static func writeChecked(
        u16URL: URL,
        outTiffURL: URL,
        width: Int,
        height: Int,
        dpi: Double,
        iccBytes: Data?,
        isCancelled: () -> Bool
    ) throws {
        guard width >= 1, height >= 1, width <= 65535, height <= 65535,
              Int64(width) * Int64(height) <= 320_000_000 else {
            throw StarSoftError("导出尺寸无效。")
        }
        let expected = Int64(width) * Int64(height) * 6
        let attrs = try FileManager.default.attributesOfItem(atPath: u16URL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? -1
        guard size == expected else {
            throw StarSoftError("16 位像素数据长度不正确，原文件未改动。")
        }
        try ProjectIO.saveAtomic(to: outTiffURL, isCancelled: isCancelled) { tmpURL in
            try writeStream(to: tmpURL, width: width, height: height, dpi: dpi, iccBytes: iccBytes) { outFH in
                let inFH = try FileHandle(forReadingFrom: u16URL)
                defer { try? inFH.close() }
                try copySamples(from: inFH, to: outFH, isCancelled: isCancelled)
            }
        }
    }

    static func exportLab(
        folder: URL,
        plane: String,
        source: SourceInfo,
        target: URL,
        isCancelled: () -> Bool
    ) throws {
        try ProjectIO.guardOutput(target: target, source: source)
        guard LabEngine.planes.contains(plane) else {
            throw StarSoftError("无效的 Lab 输出图层。")
        }
        let bandFiles = try LabEngine.bands(dir: folder, plane: plane, width: source.width, height: source.height)
        try ProjectIO.saveAtomic(to: target, isCancelled: isCancelled) { tmpURL in
            try writeStream(to: tmpURL, width: source.width, height: source.height, dpi: source.dpi, iccBytes: source.iccBytes) { outFH in
                for part in bandFiles {
                    let inFH = try FileHandle(forReadingFrom: part)
                    defer { try? inFH.close() }
                    try copySamples(from: inFH, to: outFH, isCancelled: isCancelled)
                }
            }
        }
    }

    private static func copySamples(from input: FileHandle, to output: FileHandle, isCancelled: () -> Bool) throws {
        while true {
            if isCancelled() { throw CancellationError() }
            let chunk = try input.read(upToCount: 256 * 1024)
            guard let data = chunk, !data.isEmpty else { break }
            try output.write(contentsOf: data)
        }
    }

    private static func writeStream(
        to outURL: URL,
        width: Int,
        height: Int,
        dpi: Double,
        iccBytes: Data?,
        writePixels: (FileHandle) throws -> Void
    ) throws {
        let pixelBytes = Int64(width) * Int64(height) * 6
        guard pixelBytes <= 3_900_000_000 else {
            throw StarSoftError("图像超过标准 32 位 TIFF 文件上限（4 GB）。")
        }
        let hasIcc = (iccBytes?.count ?? 0) > 0
        let iccLen = iccBytes?.count ?? 0
        let numEntries: UInt16 = hasIcc ? 12 : 11
        let ifdSize = 2 + Int(numEntries) * 12 + 4
        let extraOffset = 8 + ifdSize
        let bpsOffset = extraOffset
        let xresOffset = bpsOffset + 6
        let yresOffset = xresOffset + 8
        let iccOffset = yresOffset + 8
        var dataOffset = iccOffset + iccLen
        if (dataOffset & 1) != 0 { dataOffset += 1 }

        let dpiNum = UInt32(max(72, Int(round((dpi > 1 ? dpi : 300) * 100))))
        let dpiDen: UInt32 = 100

        var header = Data(capacity: dataOffset)
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }
        func tag(_ id: UInt16, _ type: UInt16, _ count: UInt32, _ val: UInt32) {
            appendU16(id); appendU16(type); appendU32(count); appendU32(val)
        }

        header.append(0x49); header.append(0x49) // "II"
        appendU16(42)
        appendU32(8)

        appendU16(numEntries)
        tag(256, 4, 1, UInt32(width))
        tag(257, 4, 1, UInt32(height))
        tag(258, 3, 3, UInt32(bpsOffset))
        tag(259, 3, 1, 1)
        tag(262, 3, 1, 2)
        tag(273, 4, 1, UInt32(dataOffset))
        tag(277, 3, 1, 3)
        tag(278, 4, 1, UInt32(height))
        tag(279, 4, 1, UInt32(pixelBytes))
        tag(282, 5, 1, UInt32(xresOffset))
        tag(283, 5, 1, UInt32(yresOffset))
        if hasIcc {
            tag(34675, 7, UInt32(iccLen), UInt32(iccOffset))
        }
        appendU32(0)

        appendU16(16); appendU16(16); appendU16(16)
        appendU32(dpiNum); appendU32(dpiDen)
        appendU32(dpiNum); appendU32(dpiDen)
        if let icc = iccBytes, hasIcc { header.append(icc) }
        while header.count < dataOffset { header.append(0) }

        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        let fh = try FileHandle(forWritingTo: outURL)
        defer { try? fh.close() }
        try fh.write(contentsOf: header)
        try writePixels(fh)
        try fh.synchronize()
        let endPos = try fh.offset()
        guard Int64(endPos) == Int64(dataOffset) + pixelBytes else {
            throw StarSoftError("写入数据长度不符。")
        }
    }
}
