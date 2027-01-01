// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

enum StarRange {
    static func name(_ step: Int) -> String { step == 2 ? "boost" : "soft" }
    static func active(_ d: [String: Int], _ step: Int) -> Bool {
        let p = name(step)
        return (d[p + "Range"] ?? -1) >= 0 || (d[p + "Count"] ?? -1) >= 0
    }
    static func defaults(_ step: Int) -> [String: Int] {
        let p = name(step)
        var values = [p + "Range": step == 2 ? 2500 : 4000, p + "Count": -1, p + "Fade": 15, p + "Fine": 0]
        if step == 3 { values.merge(["softGentle": 0, "softSmall": 0, "softRest": 0]) { _, v in v } }
        return values
    }
}

// Shared binary rank order and 0.01% slider lookup from the worker.
// A range gesture only changes the interval and the visible transition.
final class StarRangeGuide {
    let stamp: Int
    private let rows: [Float]
    private(set) var stats: [String: Any]
    private static let header = 10001

    init?(dir: URL, stamp: Int, stats: [String: Any]) {
        guard let total = (stats["total"] as? NSNumber)?.intValue, total >= 0,
              let data = try? Data(contentsOf: dir.appendingPathComponent("range-guide.bin")),
              data.count == (Self.header + total * 5) * 4 else { return nil }
        self.stamp = stamp
        self.stats = stats
        self.rows = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    func accept(_ current: [String: Any]) { stats = current }

    private func span(_ n: Int, _ total: Int, _ fade: Int) -> Int {
        if fade == 0 || n == total || n <= 1 { return 0 }
        let width = (min(n, total - n) * fade + 50) / 100
        return min(n - 1, max(1, width))
    }

    private func edge(_ dist: Int, _ span: Int) -> Float {
        if dist >= span { return 1 }
        let t = (Float(dist) + 0.5) / Float(span)
        return max(1 / 255.0, t * t * (3 - 2 * t))
    }

    func update(_ d: [String: Int], prefix: String, values: inout [Float]) -> Bool {
        func count(_ key: String) -> Int { (stats[key] as? NSNumber)?.intValue ?? 0 }
        let total = count("total"), oldEnd = count("automatic")
        let exact = d[prefix + "Count"] ?? -1
        let n = exact < 0 ? Int(rows[max(0, d[prefix + "Range"] ?? 0)]) : min(total, exact)
        let tail = span(n, total, d[prefix + "Fade"] ?? 0)
        var lit = [Int](repeating: 0, count: 36)
        var changed = false, actual = 0, manual = 0, previous = 0, partial = 0, limited = 0
        values.removeAll(keepingCapacity: true)
        if count("muted") == 0 {
            values.reserveCapacity(5 * total)
            for i in 0..<total {
                let j = Self.header + i * 5, code = Int(rows[j+3]), flags = code >> 6
                let inside = i < n
                let now = flags & (inside ? 1 : 4) != 0
                let before = flags & (i < oldEnd ? 1 : 4) != 0
                if inside {
                    if flags & 8 != 0 { previous += 1 }
                    if flags & 16 != 0 { partial += 1 }
                    if !now { limited += 1 }
                }
                if !now && !before { continue }
                var sign: Float = 0
                if now {
                    actual += 1
                    lit[code & 63] += 1
                    if !inside || flags & 2 != 0 { manual += 1 }
                    else if n - 1 - i < tail {
                        sign = 2 + edge(n - 1 - i, tail)
                    }
                }
                if now != before { sign = now ? 1 : -1; changed = true }
                values.append(rows[j]); values.append(rows[j+1]); values.append(rows[j+2])
                values.append(sign); values.append(rows[j+4])
            }
        }
        stats["exact"] = exact
        stats["automatic"] = n
        stats["actual"] = actual
        stats["previous"] = previous
        stats["manual"] = manual
        stats["limited"] = limited
        stats["partial"] = partial
        stats["lit"] = lit
        return changed
    }
}


final class StarHistogram: NSView {
    var bins: [Int] = []
    var selected: [Int] = []
    override func draw(_ dirtyRect: NSRect) {
        guard !bins.isEmpty, bins.count == selected.count else { return }
        let step = bounds.width / CGFloat(bins.count)
        let k = bounds.height / max(1, CGFloat(log(1 + Double(bins.max() ?? 0))))
        let w = max(1, step - 2)
        for i in bins.indices {
            let x = step * CGFloat(i)
            let h = max(1, CGFloat(log(1 + Double(bins[i]))) * k)
            Theme.rgb(62, 63, 73).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: w, height: h), xRadius: 1, yRadius: 1).fill()
            if selected[i] > 0 {
                let lit = max(1, h * CGFloat(selected[i]) / CGFloat(max(1, bins[i])))
                Theme.rgb(118, 222, 231).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: w, height: lit), xRadius: 1, yRadius: 1).fill()
            }
        }
    }
}

@MainActor
final class StarRangePanel: NSObject, NSTextFieldDelegate {
    weak var owner: MainWindowController?
    let step: Int
    let card: DarkCardView
    let body = makeVStack(spacing: 5)
    let upgrade = DarkButton("改用选星范围")
    let total = makeLabel("正在统计星点…", size: 12, weight: .semibold)
    let count = NSTextField(string: "")
    let info = makeWrappingLabel("", size: 11)
    let chart = StarHistogram()
    let position = ValueSliderRow(label: "选星范围", min: 0, max: 100, value: 0, unit: "%", precision: 100,
                                  tip: "最左 0 颗，最右全部。低段细调主星，高段快速覆盖暗星。")
    let view = SegmentedPillControl(items: ["效果", "显示选星", "仅看星点"], height: 26)
    let fine = makeSwitchRow(title: "包含极细星", tip: "扩展到通过形态和信噪比检查的细小星点。")
    private var lastCount = ""
    private var edited = false

    init(owner: MainWindowController, parent: NSStackView, step: Int) {
        self.owner = owner
        self.step = step
        let pair = owner.makeSectionCard()
        card = pair.card
        super.init()
        let p = StarRange.name(step)
        parent.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
        func add(_ v: NSView, _ stack: NSStackView) {
            v.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(v)
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        add(upgrade, pair.body)
        add(body, pair.body)
        upgrade.onClick = { [weak owner] in
            guard let owner, owner.params.step == step else { return }
            if owner.legacyMasks { owner.addFilter(copyMasks: false); return }
            let values = StarRange.defaults(step)
            owner.params.detail?.merge(values) { _, new in new }
            owner.params.current(step)?.detail.merge(values) { _, new in new }
            owner.refreshControls()
            owner.parametersChanged()
        }
        let head = makeHStack(spacing: 5)
        total.setContentHuggingPriority(.defaultLow, for: .horizontal)
        head.addArrangedSubview(total)
        head.addArrangedSubview(makeLabel("前", size: 11, color: Theme.muted))
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        count.textColor = Theme.text
        count.backgroundColor = Theme.track
        count.alignment = .center
        count.delegate = self
        count.toolTip = "输入积分亮度排名前 N 颗。回车确认，Esc 取消。拖动滑块可恢复按比例选星。"
        count.widthAnchor.constraint(equalToConstant: 72).isActive = true
        head.addArrangedSubview(count)
        head.addArrangedSubview(makeLabel("颗", size: 11, color: Theme.muted))
        add(head, body)
        add(info, body)
        chart.heightAnchor.constraint(equalToConstant: 32).isActive = true
        chart.toolTip = "原始星等分布，左亮右暗。青色为命中部分。"
        add(chart, body)
        position.onDragStart = { [weak owner] in owner?.beginAdjustment("k." + p + "Range") }
        position.onDragEnd = { [weak owner] in owner?.endAdjustment("k." + p + "Range") }
        position.onIntChanged = { [weak owner] v in
            guard let owner, !owner.suppressSlider else { return }
            owner.params.detail?[p + "Count"] = -1
            owner.params.detail?[p + "Range"] = v
            owner.parametersChanged()
        }
        add(position, body)
        owner.knob(body, key: p + "Fade", label: "选星过渡", unit: "%", tip: "只衰减排名边缘，保留亮星强度。全选时全部候选完全入选。")
        fine.toggle.onToggled = { [weak owner] flag in
            guard let owner, !owner.suppressSlider else { return }
            owner.params.detail?[p + "Fine"] = flag ? 1 : 0
            owner.refreshControls()
            owner.parametersChanged()
        }
        add(fine.container, body)
        owner.checks[p + "Fine"] = fine.toggle
        for key in StarRange.defaults(step).keys { owner.belongs[key] = step }
        view.onSelectionChanged = { [weak owner] _ in owner?.syncRangeDisplay() }
        view.toolTip = "最多标出视野内最亮的 1200 颗。仅看星点按星色和亮度显示全部命中位置。"
        add(view, body)
    }

    func controlTextDidChange(_ obj: Notification) { edited = true }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            edited = false
            textView.string = lastCount
            count.window?.makeFirstResponder(nil)
            return true
        }
        return false
    }
    func controlTextDidEndEditing(_ obj: Notification) {
        guard edited else { return }
        edited = false
        guard let n = Int(count.stringValue.trimmingCharacters(in: .whitespaces)), n >= 0, n <= Int(Int32.max),
              let owner, owner.params.step == step else { count.stringValue = lastCount; return }
        let key = StarRange.name(step) + "Count"
        if owner.params.detail?[key] != n {
            owner.params.detail?[key] = n
            owner.parametersChanged()
        }
    }

    func refresh(_ d: [String: Int]) {
        let enabled = StarRange.active(d, step), p = StarRange.name(step)
        card.isHidden = step == 2 && d["blackMask"] == 1
        upgrade.isHidden = enabled
        upgrade.title = owner?.legacyMasks == true ? "新建选星范围滤镜" : "改用选星范围"
        body.isHidden = !enabled
        owner?.sections[p + "Legacy"]?.isHidden = enabled
        if enabled && (d[p + "Count"] ?? -1) < 0 { position.intValue = d[p + "Range"] ?? 0 }
    }

    func accept(_ data: [String: Any], live: Bool) {
        func value(_ k: String) -> Int { (data[k] as? NSNumber)?.intValue ?? 0 }
        total.stringValue = "命中  \(value("actual")) / \(value("total"))"
        var parts = ["自动 \(value("automatic"))"]
        if value("manual") > 0 { parts.append("手动 \(value("manual"))") }
        if value("previous") > 0 { parts.append("已避开 \(value("previous"))") }
        if value("partial") > 0 { parts.append("补足 \(value("partial"))") }
        let limited = value("limited") - value("previous")
        if limited > 0 { parts.append("受限 \(limited)") }
        if value("following") != 0 { parts.append("跟随强化") }
        if value("muted") != 0 { parts.append("未启用") }
        info.stringValue = parts.joined(separator: "  ·  ")
        fine.label.stringValue = "包含极细星   +\(value("extra"))"
        if value("small") > 0 { fine.label.stringValue = "包含极细星和微小星   +\(value("extra") + value("small"))" }
        chart.bins = (data["hist"] as? [NSNumber] ?? []).map { $0.intValue }
        chart.selected = (data["lit"] as? [NSNumber] ?? []).map { $0.intValue }
        chart.needsDisplay = true
        lastCount = String(value("exact") >= 0 ? value("exact") : value("automatic"))
        if !edited { count.stringValue = lastCount }
        if !live { position.intValue = value("position") }
    }
}

extension MainWindowController {
    var rangeAdjusting: Bool {
        guard let owner = dragOwnerId, params.manual, !photoMode, (2...3).contains(params.step),
              StarRange.active(params.detail ?? [:], params.step) else { return false }
        let p = "k." + StarRange.name(params.step)
        return owner == p + "Skip" || owner == p + "Range" || owner == p + "Fade"
    }

    var rangeDragHint: String? {
        guard rangeAdjusting else { return nil }
        if rangePanels[params.step]?.view.selectedIndex == 2 { return "仅看星点  ·  松开精算" }
        if dragOwnerId?.hasSuffix("Fade") == true { return "选星过渡  ·  圆环越淡，权重越低" }
        return "选星  ·  青色新增，橙色移除"
    }

    func beginRangeGesture() {
        viewport.localRange = false
        guard rangeAdjusting else { return }
        viewport.rangePreviousStatus = lblCacheInfo.stringValue
        viewport.rangeSettling = false
        viewport.localRange = viewport.rangeGuide != nil && viewport.rangeStep == params.step
            && viewport.rangeOwner == (params.current(params.step)?.id ?? "")
        viewport.rangeChanging = false
        syncRangeDisplay()
    }

    func updateRangeGesture() {
        guard let guide = viewport.rangeGuide, let panel = rangePanels[params.step],
              let d = params.detail, viewport.rangeStep == params.step else { return }
        let changed = guide.update(d, prefix: StarRange.name(params.step), values: &viewport.rangeValues)
        viewport.rangeChanging = changed
        viewport.rangeImage = nil
        panel.accept(guide.stats, live: true)
        rangeSummary.stringValue = panel.total.stringValue + "    ·    " + panel.info.stringValue
        lblCacheInfo.stringValue = "当前滤镜  ·  " + panel.total.stringValue
        syncRangeDisplay()
    }

    func endRangeGesture(changed: Bool) {
        if let previous = viewport.rangePreviousStatus {
            lblCacheInfo.stringValue = changed ? "正在更新星点…" : previous
            viewport.rangePreviousStatus = nil
        }
        if viewport.localRange && changed { viewport.rangeSettling = true }
        viewport.localRange = false
        syncRangeDisplay()
    }

    func syncRangeDisplay() {
        let focus = params.current(params.step)?.id ?? ""
        let on = params.manual && !photoMode && params.step == viewport.rangeStep && focus == viewport.rangeOwner
            && StarRange.active(params.detail ?? [:], params.step)
        let mode = on ? (rangePanels[params.step]?.view.selectedIndex ?? 0) : -1
        viewport.rangeMode = mode == 0 && rangeAdjusting ? 1 : mode
        viewport.needsDisplay = true
    }

    func readRange(_ reply: [String: Any], dir: URL, live: Bool) {
        if live && viewport.localRange { return }
        guard let data = reply["range"] as? [String: Any],
              let step = data["step"] as? Int, step == params.step, let panel = rangePanels[step] else {
            if !live { viewport.clearRange(); rangeSummary.stringValue = "" }
            return
        }
        panel.accept(data, live: live)
        rangeSummary.stringValue = panel.total.stringValue + "    ·    " + panel.info.stringValue
        if rangeAdjusting { lblCacheInfo.stringValue = "当前滤镜  ·  " + panel.total.stringValue }
        let owner = params.current(step)?.id ?? ""
        guard let raw = try? Data(contentsOf: dir.appendingPathComponent("range.bin")), raw.count % 20 == 0 else {
            viewport.clearRange()
            return
        }
        if !live {
            let guideStamp = (reply["rangeGuideStamp"] as? NSNumber)?.intValue ?? 0
            if guideStamp <= 0 { viewport.rangeGuide = nil }
            else if viewport.rangeGuide?.stamp != guideStamp || viewport.rangeStep != step || viewport.rangeOwner != owner {
                viewport.rangeGuide = StarRangeGuide(dir: dir, stamp: guideStamp, stats: data)
            } else { viewport.rangeGuide?.accept(data) }
        } else if !rangeAdjusting { viewport.rangeGuide = nil }
        viewport.rangeStep = step
        viewport.rangeOwner = owner
        viewport.receiveRange(raw, live: live)
        syncRangeDisplay()
    }
}

extension ViewportView {
    func clearRange() {
        rangeGuide = nil
        localRange = false
        rangeSettling = false
        rangePreviousStatus = nil
        rangeStep = 0
        rangeMode = -1
        rangeValues = []
        rangeImage = nil
        rangeChanging = false
        needsDisplay = true
    }

    func receiveRange(_ raw: Data, live: Bool) {
        rangeValues = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        rangeImage = nil
        rangeChanging = stride(from: 3, to: rangeValues.count, by: 5).contains { rangeValues[$0] != 0 }
        if !live && rangeSettling { rangeChanging = false; rangeSettling = false }
        if !live { fadeRange() }
        needsDisplay = true
    }

    func fadeRange() {
        guard rangeChanging else { return }
        rangeChanging = false
        rangeFade.move(from: 1, to: 0, in: self, duration: 0.26)
    }

    // One small RGB buffer for every selected location, no NSView per star.
    private func drawStarMap(_ ctx: CGContext, scale: Double) {
        let k = min(1, 1440 / max(1, Double(max(bounds.width, bounds.height))))
        let w = max(1, Int(ceil(Double(bounds.width) * k)))
        let h = max(1, Int(ceil(Double(bounds.height) * k)))
        let key = [scale, panX, panY, Double(w), Double(h), k]
        if rangeImage == nil || rangeImageKey != key {
            var data = Data(count: w * h * 4)
            data.withUnsafeMutableBytes { raw in
                let pixels = raw.bindMemory(to: UInt32.self)
                var i = 0
                while i + 4 < rangeValues.count {
                    defer { i += 5 }
                    if rangeValues[i+3] < 0 { continue }
                    let x = Int((((Double(rangeValues[i]) + 0.5) * scale + panX) * k).rounded())
                    let y = Int((((Double(rangeValues[i+1]) + 0.5) * scale + panY) * k).rounded())
                    if x < 0 || y < 0 || x >= w || y >= h { continue }
                    let r = min(7, Int(Double(rangeValues[i+2]) * scale * k))
                    let color = UInt32(rangeValues[i+4])
                    for j in max(0, y-r)...min(h-1, y+r) {
                        for l in max(0, x-r)...min(w-1, x+r) {
                            let d = (j-y)*(j-y) + (l-x)*(l-x)
                            if d > r*r { continue }
                            let c = d*3 > r*r ? (color & 0xfefefe) >> 1 : color
                            pixels[j*w+l] = max(pixels[j*w+l], c)
                        }
                    }
                }
            }
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
            guard let provider = CGDataProvider(data: data as CFData) else { return }
            rangeImage = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                                 bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
                                 decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            rangeImageKey = key
        }
        if let image = rangeImage { drawCGImageFlipped(image, in: bounds, ctx: ctx) }
    }

    func drawRankedStars(_ ctx: CGContext) {
        guard rangeMode >= 0, !showStarHits, !maskVisible, !comparing, viewMode != 1 else { return }
        let scale = uPointScale()
        if rangeMode == 2 { drawStarMap(ctx, scale: scale) }
        let alpha: CGFloat = rangeChanging ? 1 : rangeFade.display(0)
        guard alpha > 0 || rangeMode == 1 else { return }
        let normal = CGMutablePath(), plus = CGMutablePath(), minus = CGMutablePath()
        let fades = (0..<12).map { _ in CGMutablePath() }
        var i = 0, visible = 0, changed = 0
        while i + 4 < rangeValues.count {
            defer { i += 5 }
            let sign = rangeValues[i+3]
            let ring = rangeMode == 1 && sign >= 0 && visible < 1200
            let delta = alpha > 0 && (sign == 1 || sign == -1) && changed < 1200
            if (rangeMode != 1 || visible >= 1200) && (alpha <= 0 || changed >= 1200) { break }
            guard ring || delta else { continue }
            let x = (Double(rangeValues[i]) + 0.5) * scale + panX
            let y = (Double(rangeValues[i+1]) + 0.5) * scale + panY
            let r = max(3.2, min(44, Double(rangeValues[i+2]) * scale + 2.5))
            let rect = CGRect(x: x-r, y: y-r, width: r*2, height: r*2)
            guard bounds.intersects(rect) else { continue }
            if ring {
                if sign >= 2 { fades[min(11, Int((sign - 2) * 11))].addEllipse(in: rect) }
                else { normal.addEllipse(in: rect) }
                visible += 1
            }
            if delta { (sign > 0 ? plus : minus).addEllipse(in: rect); changed += 1 }
        }
        ctx.saveGState()
        ctx.setLineWidth(1.05)
        func stroke(_ path: CGPath, _ color: NSColor) {
            ctx.addPath(path)
            ctx.setStrokeColor(color.cgColor)
            ctx.strokePath()
        }
        stroke(normal, Theme.rgb(203, 233, 238))
        for (index, path) in fades.enumerated() where !path.isEmpty {
            stroke(path, Theme.rgb(203, 233, 238, CGFloat(65 + index * 17) / 255))
        }
        stroke(plus, Theme.rgb(75, 227, 241, alpha))
        stroke(minus, Theme.rgb(255, 158, 87, alpha))
        ctx.restoreGState()
    }
}
