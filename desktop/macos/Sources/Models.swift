// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Foundation
import UniformTypeIdentifiers

// MARK: - Thread-Safe Atomic Flag & UTType Helper

final class AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Bool = false

    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}

func allowedTypes(_ extensions: [String]) -> [UTType] {
    var result: [UTType] = []
    for ext in extensions {
        if let t = UTType(filenameExtension: ext), !result.contains(t) {
            result.append(t)
        }
    }
    return result
}

// MARK: - Control Spec (embedded controls.json generated from worker.cjs)

struct ControlSpec: Codable {
    let controls: [String: [Int]]
    let grades: [[Int]]
    var filterKeys: [[String]]? = nil
    let coreStyles: [String: [String: Double]]?
}

// MARK: - LocalMask (U Point for Step 1 Zone / Step 2 Boost / Step 3 Soft)

final class LocalMask {
    var id: String = "u1"
    var name: String = "控制点 1"
    var kind: String = "point"       // "point" | "line"
    var polarity: String = "add"     // "add" | "replace" | "exclude"
    var source: String? = nil        // "inherit" | "follow" | "original" | "only"
    var group: String? = nil
    var anchor: String? = nil
    var sx: Double? = nil
    var sy: Double? = nil
    var include: [String]? = nil
    var exclude: [String]? = nil
    var on: Bool = true

    var cx: Double = 0.5
    var cy: Double = 0.5
    var rx: Double = 0.16
    var ry: Double = 0.16
    var gap: Double = 0.12
    var angle: Double = 0.0

    var op: Int = 100
    var lm: Int = 50
    var chr: Int = 50
    var df: Int = 50

    // Per-control-point optical recipe
    var model: Int = 2               // 0=moffat, 1=psf, 2=filter
    var amount: Int = 240
    var size: Int = 112
    var swell: Int = 100
    var coreStrength: Int = 100
    var coreBlend: Int = 60
    var midResponse: Int = 45
    var sat: Int = 100
    var warmth: Int = 0
    var hue: Int = 0
    var threshold: Int = 19
    var transition: Int = 50
    var smode: Int = 0               // 0=screen, 1=linearDodge, 2=dodge, 3=lighten
    var far: Int = 28
    var tint: Int = 85
    var comp: Int = 100
    var lockCore: Int = 1            // serialized as "lock"
    var adaptive: Int = 1
    var repair: Int = 1

    func clone() -> LocalMask {
        let m = LocalMask()
        m.id = id; m.name = name; m.kind = kind; m.polarity = polarity; m.on = on
        m.source = source; m.group = group; m.anchor = anchor
        m.sx = sx; m.sy = sy
        m.include = include; m.exclude = exclude
        m.cx = cx; m.cy = cy; m.rx = rx; m.ry = ry; m.gap = gap; m.angle = angle
        m.op = op; m.lm = lm; m.chr = chr; m.df = df
        m.model = model; m.amount = amount; m.size = size; m.swell = swell
        m.coreStrength = coreStrength; m.coreBlend = coreBlend; m.midResponse = midResponse
        m.sat = sat; m.warmth = warmth; m.hue = hue
        m.threshold = threshold; m.transition = transition; m.smode = smode
        m.far = far; m.tint = tint; m.comp = comp
        m.lockCore = lockCore; m.adaptive = adaptive; m.repair = repair
        return m
    }

    func syncRecipe(from other: LocalMask) {
        op = other.op; lm = other.lm; chr = other.chr; df = other.df
        model = other.model; amount = other.amount; size = other.size; swell = other.swell
        coreStrength = other.coreStrength; coreBlend = other.coreBlend; midResponse = other.midResponse
        sat = other.sat; warmth = other.warmth; hue = other.hue
        threshold = other.threshold; transition = other.transition; smode = other.smode
        far = other.far; tint = other.tint; comp = other.comp
        lockCore = other.lockCore; adaptive = other.adaptive; repair = other.repair
    }

    func sameAs(_ o: LocalMask?) -> Bool {
        guard let o = o else { return false }
        return source == o.source && group == o.group && anchor == o.anchor
            && sx == o.sx && sy == o.sy
            && (include ?? []) == (o.include ?? [])
            && (exclude ?? []) == (o.exclude ?? [])
            && id == o.id && name == o.name && kind == o.kind
            && polarity == o.polarity && on == o.on
            && abs(cx - o.cx) < 1e-9 && abs(cy - o.cy) < 1e-9
            && abs(rx - o.rx) < 1e-9 && abs(ry - o.ry) < 1e-9
            && abs(gap - o.gap) < 1e-9 && abs(angle - o.angle) < 1e-9
            && op == o.op && lm == o.lm && chr == o.chr && df == o.df
            && model == o.model && amount == o.amount && size == o.size && swell == o.swell
            && coreStrength == o.coreStrength && coreBlend == o.coreBlend && midResponse == o.midResponse
            && sat == o.sat && warmth == o.warmth && hue == o.hue
            && threshold == o.threshold && transition == o.transition && smode == o.smode
            && far == o.far && tint == o.tint && comp == o.comp
            && lockCore == o.lockCore && adaptive == o.adaptive && repair == o.repair
    }

    func toWorkerDict() -> [String: Any] {
        var d: [String: Any] = [
            "id": id, "name": name, "kind": kind, "polarity": polarity, "on": on,
            "cx": cx, "cy": cy, "rx": rx, "ry": ry, "gap": gap, "angle": angle,
            "op": op, "lm": lm, "chr": chr, "df": df,
            "model": model, "amount": amount, "size": size, "swell": swell,
            "coreStrength": coreStrength, "coreBlend": coreBlend, "midResponse": midResponse,
            "sat": sat, "warmth": warmth, "hue": hue,
            "threshold": threshold, "transition": transition, "smode": smode,
            "far": far, "tint": tint, "comp": comp, "lock": lockCore,
            "adaptive": adaptive, "repair": repair
        ]
        if let v = source { d["source"] = v }
        if let v = group { d["group"] = v }
        if let v = anchor { d["anchor"] = v }
        if let v = sx { d["sx"] = v }
        if let v = sy { d["sy"] = v }
        if let v = include { d["include"] = v }
        if let v = exclude { d["exclude"] = v }
        return d
    }

    func toZoneDict() -> [String: Any] {
        var d: [String: Any] = [
            "id": id, "kind": kind, "name": name, "on": on, "polarity": polarity,
            "op": op, "lm": lm, "chr": chr, "df": df,
            "cx": cx, "cy": cy, "rx": rx, "ry": ry, "gap": gap, "angle": angle
        ]
        if let v = sx { d["sx"] = v }
        if let v = sy { d["sy"] = v }
        if let v = group { d["group"] = v }
        return d
    }

    static func fromDict(_ d: [String: Any]) -> LocalMask {
        func gi(_ k: String, _ def: Int) -> Int {
            if let v = d[k] as? Int { return v }
            if let v = d[k] as? NSNumber { return v.intValue }
            return def
        }
        func gd(_ k: String, _ def: Double) -> Double {
            if let v = d[k] as? Double { return v }
            if let v = d[k] as? NSNumber { return v.doubleValue }
            return def
        }
        func gs(_ k: String) -> String? {
            if let v = d[k] as? String { return v }
            return nil
        }
        let m = LocalMask()
        m.id = gs("id") ?? "m1"
        m.name = gs("name") ?? "控制点 1"
        m.kind = gs("kind") ?? "point"
        m.polarity = gs("polarity") ?? "add"
        if let b = d["on"] as? Bool { m.on = b }
        else if let n = d["on"] as? NSNumber { m.on = n.boolValue }
        else { m.on = true }
        m.source = gs("source")
        m.group = gs("group")
        m.anchor = gs("anchor")
        if let v = d["sx"] as? NSNumber { m.sx = v.doubleValue }
        if let v = d["sy"] as? NSNumber { m.sy = v.doubleValue }
        if let arr = d["include"] as? [Any] { m.include = arr.map { "\($0)" } }
        if let arr = d["exclude"] as? [Any] { m.exclude = arr.map { "\($0)" } }
        m.cx = gd("cx", 0.5); m.cy = gd("cy", 0.5)
        m.rx = gd("rx", 0.16); m.ry = gd("ry", m.rx)
        m.gap = gd("gap", 0.12); m.angle = gd("angle", 0.0)
        m.op = gi("op", 100); m.lm = gi("lm", 50); m.chr = gi("chr", 50); m.df = gi("df", 50)
        m.model = gi("model", 2); m.amount = gi("amount", 240); m.size = gi("size", 112)
        m.swell = gi("swell", 100); m.coreStrength = gi("coreStrength", 100); m.coreBlend = gi("coreBlend", 60); m.midResponse = gi("midResponse", 45)
        m.sat = gi("sat", 100); m.warmth = gi("warmth", 0); m.hue = gi("hue", 0)
        m.threshold = gi("threshold", 19); m.transition = gi("transition", 50); m.smode = gi("smode", 0)
        m.far = gi("far", 28); m.tint = gi("tint", 85); m.comp = gi("comp", 100)
        if d["lock"] != nil { m.lockCore = gi("lock", 1) } else { m.lockCore = gi("lockCore", 1) }
        m.adaptive = gi("adaptive", 1); m.repair = gi("repair", 1)
        return m
    }
}

// MARK: - RenderParams

final class RenderParams {
    static let looks = ["HDF", "辉光", "黑柔", "白柔", "横纹", "光华"]
    var photo = false
    var filters: [FilterLayer] = []
    var manual: Bool = false
    var step: Int = 1
    var detail: [String: Int]? = nil
    var inCurve: [[Int]]? = nil
    var outCurve: [[Int]]? = nil
    var localMasks: [LocalMask]? = nil
    var boostMasks: [LocalMask]? = nil
    var zoneMasks: [LocalMask]? = nil
    var quickLimit: Int = 0
    var follow: Bool = false
    var graded: Bool = false
    var rescue: Bool = false
    var coreStyle: Int = 0      // 0 = tight (紧致), 1 = full (饱满)
    var shrink: Int = 50
    var boost: Int = 50
    var soft: Int = 50
    var coreStrength: Int = 100
    var coreBlend: Int = 60
    var midResponse: Int = 45
    var opticalKnee: Bool = false
    var range: Int = 112
    var sat: Int = 100

    func clone() -> RenderParams {
        captureFilters()
        let p = RenderParams()
        p.filters = filters.map { $0.copy() }
        p.photo = photo; p.manual = manual; p.step = step
        p.detail = detail
        p.inCurve = inCurve
        p.outCurve = outCurve
        p.localMasks = localMasks?.map { $0.clone() }
        p.boostMasks = boostMasks?.map { $0.clone() }
        p.zoneMasks = zoneMasks?.map { $0.clone() }
        p.quickLimit = quickLimit
        p.follow = follow; p.graded = graded; p.rescue = rescue
        p.coreStyle = coreStyle
        p.shrink = shrink; p.boost = boost; p.soft = soft
        p.coreStrength = coreStrength; p.coreBlend = coreBlend; p.midResponse = midResponse; p.opticalKnee = opticalKnee
        p.range = range; p.sat = sat
        return p
    }

    func toWorkerSettings(historyIndex: Int, restoreEntry: Bool, displayFrame: Int, useGpu: Bool, maskView: Int) -> [String: Any] {
        var d: [String: Any] = [
            "shrink": shrink, "boost": boost, "soft": soft, "range": range, "sat": sat,
            "coreStyle": coreStyle, "coreStrength": coreStrength, "coreBlend": coreBlend,
            "midResponse": midResponse, "opticalKnee": opticalKnee,
            "graded": graded, "rescue": rescue, "follow": follow, "quickLimit": quickLimit,
            "historyIndex": historyIndex, "restoreEntry": restoreEntry && historyIndex >= 0,
            "compare": true, "deferHistory": true, "frame": displayFrame,
            "gpu": useGpu, "manual": manual, "step": step, "picker": true, "rangeGuide": true, "view": maskView
        ]
        if let det = detail { d["detail"] = det }
        captureFilters()
        if !filters.isEmpty { d["filters"] = filters.map { $0.workerDict() } }
        if current(1) == nil {
            if let c = inCurve { d["inCurve"] = c }
            if let c = outCurve { d["outCurve"] = c }
            if let zm = zoneMasks, !zm.isEmpty { d["zoneMasks"] = zm.map { $0.toZoneDict() } }
        }
        if current(2) == nil, let bm = boostMasks, !bm.isEmpty { d["boostMasks"] = bm.map { $0.toWorkerDict() } }
        if current(3) == nil, let lm = localMasks, !lm.isEmpty { d["localMasks"] = lm.map { $0.toWorkerDict() } }
        return d
    }

    static func fromDict(_ d: [String: Any]) -> RenderParams {
        func gi(_ k: String, _ def: Int) -> Int { (d[k] as? NSNumber)?.intValue ?? def }
        func gb(_ k: String, _ def: Bool) -> Bool { (d[k] as? NSNumber)?.boolValue ?? def }
        let p = RenderParams()
        p.photo = gb("photo", false)
        p.manual = gb("manual", false)
        p.step = gi("step", 1)
        if let det = d["detail"] as? [String: Any] {
            var map: [String: Int] = [:]
            for (k, v) in det {
                if let n = v as? NSNumber { map[k] = n.intValue }
            }
            p.detail = map
        }
        func parseCurve(_ k: String) -> [[Int]]? {
            guard let arr = d[k] as? [[Any]], arr.count >= 2 else { return nil }
            let out = arr.compactMap { pair -> [Int]? in
                guard pair.count == 2,
                      let x = (pair[0] as? NSNumber)?.intValue,
                      let y = (pair[1] as? NSNumber)?.intValue else { return nil }
                return [x, y]
            }
            return out.count >= 2 ? out : nil
        }
        func parseMasks(_ k: String) -> [LocalMask]? {
            guard let arr = d[k] as? [[String: Any]], !arr.isEmpty else { return nil }
            return arr.map { LocalMask.fromDict($0) }
        }
        p.inCurve = parseCurve("inCurve")
        p.outCurve = parseCurve("outCurve")
        p.localMasks = parseMasks("localMasks")
        p.boostMasks = parseMasks("boostMasks")
        p.zoneMasks = parseMasks("zoneMasks")
        if let rows = d["filters"] as? [[String: Any]] {
            p.filters = rows.map { FilterLayer(dict: $0) }
            for row in p.filters where row.selected { p.project(row) }
        }
        p.quickLimit = gi("quickLimit", 0)
        p.follow = gb("follow", false)
        p.graded = gb("graded", false)
        p.rescue = gb("rescue", false)
        p.coreStyle = gi("coreStyle", 0)
        p.shrink = gi("shrink", 50)
        p.boost = gi("boost", 50)
        p.soft = gi("soft", 50)
        p.coreStrength = gi("coreStrength", 100)
        p.coreBlend = gi("coreBlend", 60)
        p.midResponse = gi("midResponse", 45)
        p.opticalKnee = gb("opticalKnee", false)
        p.range = gi("range", 112)
        p.sat = gi("sat", 100)
        return p
    }
}

// MARK: - SourceInfo

final class SourceInfo {
    var fromPhotoshop: Bool = false
    var docId: Int = 0
    var docName: String = ""
    var width: Int = 0
    var height: Int = 0
    var depth: Int = 16
    var profile: String = "sRGB IEC61966-2.1"
    var mode: String = "pair"   // "pair" | "stars"
    var screen: Bool = false
    var inputName: String = ""
    var backgroundName: String = ""
    var dpi: Double = 300
    var iccBytes: Data? = nil
    var inputPath: String? = nil
    var backgroundPath: String? = nil
    var projectPath: String? = nil
    var assumedSrgb: Bool = false
}

// MARK: - History

final class HistoryEntry {
    let at: String
    let parent: Int?
    let settings: RenderParams
    private var changeText: String?

    init(at: String, parent: Int?, settings: RenderParams) {
        self.at = at
        self.parent = parent
        self.settings = settings
    }

    var timeLabel: String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: at) ?? ISO8601DateFormatter().date(from: at)
        guard let d = date else { return "—" }
        let df = DateFormatter()
        df.dateFormat = "MM/dd  HH:mm:ss"
        return df.string(from: d)
    }

    private static func getDetail(_ d: [String: Int]?, _ k: String, _ def: Int) -> Int {
        d?[k] ?? def
    }

    var stageLabel: String {
        let s = settings
        if !s.manual {
            return "快速  ·  " + (s.coreStyle == 1 ? "饱满" : "紧致") + (s.quickLimit == 150 ? " · 150 颗" : "")
        }
        if s.photo { return "通用柔焦  ·  " + RenderParams.looks[max(0, min(5, Self.getDetail(s.detail, "pfStyle", 0)))] }
        if s.step == 1 { return "①  分区缩星" }
        if s.step == 2 { return "②  强化  ·  " + (Self.getDetail(s.detail, "coreStyle", 0) == 1 ? "饱满" : "紧致") }
        let model = Self.getDetail(s.detail, "model", 2)
        let models = ["经典柔焦", "PSF 星晕", "柔焦镜"]
        return "③  " + models[max(0, min(models.count - 1, model))]
    }

    var valuesLabel: String {
        if let c = changeText { return c }
        let s = settings
        let d = s.detail
        if s.photo { return String(format: "强度 %d%%    范围 %d    门槛 %d%%", Self.getDetail(d,"pfAmount",62), Self.getDetail(d,"pfRadius",52), Self.getDetail(d,"pfGate",62)) }
        if !s.manual {
            return String(format: "缩 %d   强 %d   柔 %d   核 %d   渡 %d%@",
                          s.shrink, s.boost, s.soft, s.coreStrength, s.coreBlend, s.follow ? "   跟随" : "")
        }
        if s.step == 1 {
            let prof = Self.getDetail(d, "profile", 0)
            let profs = ["自动", "C 主星", "D 细星", "关闭保护"]
            return String(format: "银河内 %d%%    银河外 %d%%    %@",
                          Self.getDetail(d, "inner", 50), Self.getDetail(d, "outer", 80),
                          profs[max(0, min(profs.count - 1, prof))])
        }
        if s.step == 2 {
            return String(format: "%d 层    强化 %d%%    星核 %d%%    保色 %d%%",
                          Self.getDetail(d, "layers", 3), Self.getDetail(d, "opacity", 50),
                          Self.getDetail(d, "core", 0), Self.getDetail(d, "keep", 60))
        }
        let model = Self.getDetail(d, "model", 2)
        let mc = s.localMasks?.count ?? 0
        var text = String(format: "柔 %d   范围 %d   饱和 %d",
                          Self.getDetail(d, "amount", 240), Self.getDetail(d, "size", 100), Self.getDetail(d, "sat", 100))
        if model == 2 {
            text += String(format: "   核 %d   渡 %d", Self.getDetail(d, "coreStrength", 100), Self.getDetail(d, "coreBlend", 60))
        }
        if mc > 0 { text += "   局部 \(mc)" }
        return text
    }

    private static let labels: [String: String] = [
        "curveMagMain": "曲线主星", "curveMagBright": "曲线次亮星", "curveMagMiddle": "曲线中亮星", "curveMagFine": "曲线普通细星", "curveMagDust": "曲线极暗碎星",
        "magMain": "主星", "magBright": "次亮星", "magMiddle": "中亮星", "magFine": "普通细星", "magDust": "极暗碎星",
        "rescue": "星核保色", "colorBlend": "核晕色彩过渡",
        "inner": "银河内", "outer": "银河外", "balance": "疏密平衡", "opacity": "强化",
        "layers": "叠加", "core": "星核强化", "keep": "保色", "amount": "柔焦", "swell": "膨胀",
        "size": "范围", "sat": "饱和度", "coreStrength": "星核强度", "coreBlend": "核晕过渡", "midResponse": "中暗星响应",
        "transition": "过渡", "tint": "光晕保色", "grade": "星等分级", "comp": "背景补偿", "far": "远晕占比",
        "boostRange": "强化选星范围", "boostCount": "强化选星", "boostFade": "强化选星过渡",
        "softRange": "柔焦选星范围", "softCount": "柔焦选星", "softFade": "柔焦选星过渡",
        "threshold": "亮星门槛", "radius": "蒙版半径", "cut": "强化门槛", "limit": "选星上限", "strength": "蒙版强度",
        "black": "黑场", "white": "白场", "gamma": "中间调", "smooth": "羽化平滑", "grad": "去渐变"
    ]

    private static let options: [String: [String]] = [
        "sblend": ["星点混合", "自动", "线性减淡", "滤色", "变亮"],
        "sky": ["银河蒙版", "自动", "夏银拱", "冬银拱", "手动"],
        "boostFine": ["强化极细星", "关", "开"], "softFine": ["柔焦极细星", "关", "开"],
        "graded": ["滑块分档", "关", "开"], "curveGraded": ["曲线分档", "关", "开"],
        "inCurveMode": ["银河内", "强度滑块", "自定义曲线", "旧叠加"],
        "outCurveMode": ["银河外", "强度滑块", "自定义曲线", "旧叠加"],
        "profile": ["缩星保护", "自动", "C 主星", "D 细星", "关闭"],
        "follow": ["跟随强化蒙版", "关", "开"],
        "blackMask": ["蒙版", "自动", "手刷"],
        "lock": ["护核", "关", "开"],
        "adaptive": ["自适应", "关", "开"],
        "repair": ["修复", "关", "开"],
        "bmode": ["强化", "滤色", "线性减淡", "颜色减淡", "变亮"],
        "smode": ["柔焦", "滤色", "线性减淡", "颜色减淡", "变亮"]
    ]

    func describeChange(from old: RenderParams) {
        let s = settings
        if s.manual != old.manual || (s.manual && s.step != old.step) { return }
        if s.manual {
            let rows = s.filters.filter { $0.step == s.step }
            let prev = old.filters.filter { $0.step == s.step }
            if rows.count > max(1, prev.count) { changeText = "添加滤镜"; return }
            if rows.count < prev.count { changeText = "删除滤镜"; return }
            if !prev.isEmpty && prev.map({ $0.id }) != rows.map({ $0.id }) { changeText = "调整滤镜顺序"; return }
            for row in rows {
                guard let before = prev.first(where: { $0.id == row.id }) else { continue }
                if before.name != row.name { changeText = "重命名 · \(row.name)"; return }
                if before.on != row.on { changeText = (row.on ? "开启 · " : "关闭 · ") + row.name; return }
                if before.opacity != row.opacity { changeText = "\(row.name) · \(row.opacity)%"; return }
            }
        }
        if s.photo { return }
        var changes: [String] = []
        func add(_ name: String, _ a: Int, _ b: Int, _ unit: String) {
            if a != b { changes.append("\(name)  \(a) → \(b)\(unit)") }
        }
        if !s.manual {
            add("缩星", old.shrink, s.shrink, "%")
            add("强化", old.boost, s.boost, "%")
            add("柔焦", old.soft, s.soft, "%")
            add("范围", old.range, s.range, "%")
            add("饱和度", old.sat, s.sat, "%")
            add("星核强度", old.coreStrength, s.coreStrength, "%")
            add("核晕过渡", old.coreBlend, s.coreBlend, "%")
            add("中暗星响应", old.midResponse, s.midResponse, "%")
            if old.graded != s.graded { changes.append(s.graded ? "开启分档缩星" : "关闭分档缩星") }
            if old.rescue != s.rescue { changes.append(s.rescue ? "开启星核保色" : "关闭星核保色") }
            if old.follow != s.follow { changes.append(s.follow ? "跟随强化蒙版" : "全图选星") }
        } else if let od = old.detail, let nd = s.detail {
            for (k, lbl) in Self.labels {
                guard let a = od[k], let b = nd[k], a != b else { continue }
                if k == "boostRange" || k == "softRange" {
                    changes.append(lbl + "  " + (b < 0 ? "旧门槛" : String(format: "%.2f%%", Double(b)/100)))
                } else if k == "boostCount" || k == "softCount" {
                    changes.append(lbl + "  " + (b < 0 ? "按比例" : "前 \(b) 颗"))
                } else if k == "threshold" || k == "cut" || k == "radius" {
                    changes.append(String(format: "%@  %.1f → %.1f%@", lbl, Double(a) / 10.0, Double(b) / 10.0, k == "radius" ? "×" : ""))
                } else if k == "limit" {
                    changes.append("\(lbl)  \(a <= 0 ? "自适应" : "\(a) 颗") → \(b <= 0 ? "自适应" : "\(b) 颗")")
                } else {
                    add(lbl, a, b, k == "layers" ? " 层" : k == "smooth" ? "" : "%")
                }
            }
            for (k, arr) in Self.options {
                if let a = od[k], let b = nd[k], a != b, b >= 0, b + 1 < arr.count {
                    changes.append("\(arr[0])  \(arr[b + 1])")
                }
            }
            if old.inCurve != s.inCurve { changes.append("银河内曲线") }
            if old.outCurve != s.outCurve { changes.append("银河外曲线") }
            if !Self.masksEqual(old.zoneMasks, s.zoneMasks) { changes.append("银河局部") }
            if !Self.masksEqual(old.boostMasks, s.boostMasks) { changes.append("局部强化") }
            if !Self.masksEqual(old.localMasks, s.localMasks) {
                let ac = old.localMasks?.count ?? 0
                let bc = s.localMasks?.count ?? 0
                if bc > ac, let last = s.localMasks?.last { changes.append("+ \(last.name)") }
                else if bc < ac { changes.append("删除局部蒙版") }
                else { changes.append("局部柔焦  \(bc) 个蒙版") }
            }
        }
        if !changes.isEmpty && changes.count <= 2 {
            changeText = changes.joined(separator: "     ")
        }
    }

    private static func masksEqual(_ a: [LocalMask]?, _ b: [LocalMask]?) -> Bool {
        let al = a ?? [], bl = b ?? []
        if al.count != bl.count { return false }
        for i in 0..<al.count { if !al[i].sameAs(bl[i]) { return false } }
        return true
    }
}

final class HistoryList {
    let version: Int
    let entries: [HistoryEntry]
    let active: Int

    init(version: Int, entries: [HistoryEntry], active: Int) {
        self.version = version
        self.entries = entries
        self.active = active
    }

    static func load(dir: URL) throws -> HistoryList {
        let data = try Data(contentsOf: dir.appendingPathComponent("history.json"))
        return try parse(data: data)
    }

    static func parse(data: Data) throws -> HistoryList {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StarSoftError("工程历史文件格式无效。")
        }
        let version = (root["version"] as? NSNumber)?.intValue ?? 1
        if version > 5 && version != 7 {
            throw StarSoftError("此工程需要更新版本的 MingStarSoft Desktop 打开。")
        }
        let active = (root["active"] as? NSNumber)?.intValue ?? 0
        guard let rawEntries = root["entries"] as? [[String: Any]] else {
            throw StarSoftError("工程历史缺少记录列表。")
        }
        guard rawEntries.indices.contains(active) else { throw StarSoftError("工程历史中的当前步骤已失效。") }
        var entries: [HistoryEntry] = []
        for raw in rawEntries {
            let at = raw["at"] as? String ?? ""
            let parent = (raw["parent"] as? NSNumber)?.intValue
            let settingsDict = raw["settings"] as? [String: Any] ?? [:]
            entries.append(HistoryEntry(at: at, parent: parent, settings: RenderParams.fromDict(settingsDict)))
        }
        if entries.count > 1 {
            for i in 1..<entries.count {
                let from = entries[i].parent ?? (i - 1)
                if from >= 0 && from < i {
                    entries[i].describeChange(from: entries[from].settings)
                }
            }
        }
        return HistoryList(version: version, entries: entries, active: active)
    }
}

// MARK: - WorkspaceState

struct WorkspaceState: Codable {
    var x: Double = 0
    var y: Double = 0
    var w: Double = 1400
    var h: Double = 870
    var live: Bool = false
    var split: Double = 0.5
    var folds: [String: Bool] = [:]
}

// MARK: - Error Types

struct StarSoftError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct ReeditError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - Shared Helpers

@inline(__always)
func uClamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
    v < lo ? lo : (v > hi ? hi : v)
}

func isTiffPath(_ path: String) -> Bool {
    let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
    return ext == "tif" || ext == "tiff"
}
