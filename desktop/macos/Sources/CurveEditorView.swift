// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

// 1:1 Adobe Camera Raw Spline Curve Plot (256x256 + 10px pad)
final class CurvePlotView: NSView {
    static let plotSize: CGFloat = 256
    static let pad: CGFloat = 10

    var userPoints: [[Int]]? = nil { didSet { needsDisplay = true } }
    var isEnabled: Bool = true { didSet { needsDisplay = true } }

    var onPointsChanged: (([[Int]]?, Bool) -> Void)? // (points, isLiveDrag)
    var onCommit: (() -> Void)?
    var onReadingChanged: ((String) -> Void)?

    private var activeIndex: Int = -1
    private var dragging = false
    private var dirty = false
    private var removingPoint = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.plotSize + Self.pad * 2, height: Self.plotSize + Self.pad * 2)
    }

    private func editablePoints() -> [[Int]] {
        if let raw = userPoints, raw.count >= 2 { return raw }
        return [[0, 0], [255, 255]]
    }

    private static func normalize(_ pts: [[Int]]) -> [[Int]]? {
        guard pts.count >= 2 else { return nil }
        if pts.count == 2 && pts[0] == [0, 0] && pts[1] == [255, 255] { return nil }
        return pts
    }

    private func findHit(_ pts: [[Int]], at pt: NSPoint) -> Int {
        var best = -1
        var bestD: CGFloat = 12.0
        for i in 0..<pts.count {
            let px = Self.pad + CGFloat(pts[i][0])
            let py = Self.pad + CGFloat(255 - pts[i][1])
            let d = hypot(pt.x - px, pt.y - py)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    func resetSelection() {
        activeIndex = -1
        updateReading()
        needsDisplay = true
    }

    func updateReading() {
        let pts = editablePoints()
        let text: String
        if removingPoint {
            text = "松开删除当前控制点"
        } else if activeIndex >= 0 && activeIndex < pts.count {
            text = "入 \(pts[activeIndex][0])   出 \(pts[activeIndex][1])   (\(pts.count - 2) 个点)"
        } else if pts.count > 2 || pts[0] != [0, 0] || pts[pts.count - 1] != [255, 255] {
            text = "已添加 \(pts.count - 2) 个控制点 · 点曲线继续添加"
        } else {
            text = "初始直线 · 点曲线任意处添加控制点"
        }
        onReadingChanged?(text)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let p = convert(event.locationInWindow, from: nil)
        var pts = editablePoints()
        let hit = findHit(pts, at: p)

        if event.clickCount == 2 && hit > 0 && hit < pts.count - 1 {
            pts.remove(at: hit)
            activeIndex = -1
            let norm = Self.normalize(pts)
            userPoints = norm
            onPointsChanged?(norm, true)
            onCommit?()
            updateReading()
            return
        }
        if hit >= 0 {
            activeIndex = hit
        } else {
            guard pts.count < 16 else { return }
            var nx = max(1, min(254, Int((p.x - Self.pad).rounded())))
            let ny = max(0, min(255, Int((Self.plotSize - (p.y - Self.pad)).rounded())))
            var insertAt = 1
            while insertAt < pts.count && pts[insertAt][0] < nx { insertAt += 1 }
            let loX = pts[insertAt - 1][0] + 2
            let hiX = (insertAt < pts.count ? pts[insertAt][0] : 255) - 2
            guard loX <= hiX else { return }
            nx = max(loX, min(hiX, nx))
            pts.insert([nx, ny], at: insertAt)
            activeIndex = insertAt
            let norm = Self.normalize(pts)
            userPoints = norm
            dirty = true
            onPointsChanged?(norm, true)
        }
        window?.makeFirstResponder(self)
        dragging = true
        removingPoint = false
        updateReading()
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        guard isEnabled && !dragging else { return }
        let p = convert(event.locationInWindow, from: nil)
        var pts = editablePoints()
        let hit = findHit(pts, at: p)
        if hit > 0 && hit < pts.count - 1 {
            pts.remove(at: hit)
            activeIndex = -1
            let norm = Self.normalize(pts)
            userPoints = norm
            onPointsChanged?(norm, true)
            onCommit?()
            updateReading()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging && activeIndex >= 0 else { return }
        let pos = convert(event.locationInWindow, from: nil)
        let pts = editablePoints()
        guard activeIndex < pts.count else { return }
        let isInterior = activeIndex > 0 && activeIndex < pts.count - 1
        let outMargin: CGFloat = 26.0
        let outside = isInterior && (pos.x < -outMargin || pos.x > bounds.width + outMargin || pos.y < -outMargin || pos.y > bounds.height + outMargin)
        if outside {
            if !removingPoint {
                removingPoint = true
                dirty = true
                var previewPts = pts
                previewPts.remove(at: activeIndex)
                onPointsChanged?(Self.normalize(previewPts), true)
                updateReading()
                needsDisplay = true
            }
            return
        }
        removingPoint = false
        let rawX = Int((pos.x - Self.pad).rounded())
        let rawY = Int((Self.plotSize - (pos.y - Self.pad)).rounded())
        moveActivePoint(targetX: rawX, targetY: rawY, live: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        if removingPoint && activeIndex > 0 {
            var pts = editablePoints()
            if activeIndex < pts.count - 1 {
                pts.remove(at: activeIndex)
                let norm = Self.normalize(pts)
                userPoints = norm
                onPointsChanged?(norm, false)
                dirty = true
            }
            activeIndex = -1
        }
        removingPoint = false
        updateReading()
        needsDisplay = true
        if dirty {
            dirty = false
            onCommit?()
        }
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled && !dragging else { super.keyDown(with: event); return }
        var pts = editablePoints()
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace / Forward Delete
            if activeIndex > 0 && activeIndex < pts.count - 1 {
                pts.remove(at: activeIndex)
                activeIndex = -1
                let norm = Self.normalize(pts)
                userPoints = norm
                onPointsChanged?(norm, true)
                onCommit?()
                updateReading()
                return
            }
        }
        guard activeIndex >= 0 && activeIndex < pts.count else { super.keyDown(with: event); return }
        let step = event.modifierFlags.contains(.shift) ? 5 : 1
        switch event.keyCode {
        case 123: moveActivePoint(targetX: pts[activeIndex][0] - step, targetY: pts[activeIndex][1], live: true); dirty = false; onCommit?()
        case 124: moveActivePoint(targetX: pts[activeIndex][0] + step, targetY: pts[activeIndex][1], live: true); dirty = false; onCommit?()
        case 126: moveActivePoint(targetX: pts[activeIndex][0], targetY: pts[activeIndex][1] + step, live: true); dirty = false; onCommit?()
        case 125: moveActivePoint(targetX: pts[activeIndex][0], targetY: pts[activeIndex][1] - step, live: true); dirty = false; onCommit?()
        default: super.keyDown(with: event)
        }
    }

    private func moveActivePoint(targetX: Int, targetY: Int, live: Bool) {
        var pts = editablePoints()
        guard activeIndex >= 0 && activeIndex < pts.count else { return }
        let minX = activeIndex == 0 ? 0 : pts[activeIndex - 1][0] + 2
        let maxX = activeIndex == pts.count - 1 ? 255 : pts[activeIndex + 1][0] - 2
        let nx = max(minX, min(maxX, targetX))
        let ny = max(0, min(255, targetY))
        if pts[activeIndex][0] == nx && pts[activeIndex][1] == ny { return }
        pts[activeIndex] = [nx, ny]
        let norm = Self.normalize(pts)
        userPoints = norm
        dirty = true
        updateReading()
        needsDisplay = true
        if live { onPointsChanged?(norm, true) }
    }

    static func splinePath(_ pts: [[Int]]) -> NSBezierPath {
        let n = pts.count
        var k = [Double](repeating: 0, count: n)
        var u = [Double](repeating: 0, count: n)
        if n > 2 {
            for j in 1..<(n - 1) {
                let a = Double(pts[j - 1][0]), b = Double(pts[j][0]), c = Double(pts[j + 1][0])
                let t = (b - a) / (c - a), p = 2.0 + t * k[j - 1]
                k[j] = (t - 1.0) / p
                u[j] = (6.0 * (Double(pts[j + 1][1] - pts[j][1]) / (c - b) - Double(pts[j][1] - pts[j - 1][1]) / (b - a)) / (c - a) - t * u[j - 1]) / p
            }
            for j in stride(from: n - 2, through: 0, by: -1) {
                k[j] = k[j] * k[j + 1] + u[j]
            }
        }
        let path = NSBezierPath()
        var started = false
        func addPt(_ x: Double, _ y: Double) {
            let p = NSPoint(x: Double(Self.pad) + x, y: Double(Self.pad) + (255.0 - y))
            if !started { path.move(to: p); started = true } else { path.line(to: p) }
        }
        if pts[0][0] > 0 { addPt(0, Double(pts[0][1])) }
        for j in 1..<n {
            let a = pts[j - 1][0], b = pts[j][0]
            for x in a...b {
                let t = Double(x - a) / Double(b - a), s = 1.0 - t
                let y = Double(pts[j - 1][1]) * s + Double(pts[j][1]) * t
                    + ((s * s * s - s) * k[j - 1] + (t * t * t - t) * k[j]) * Double((b - a) * (b - a)) / 6.0
                addPt(Double(x), max(0, min(255, y)))
            }
        }
        if pts[n - 1][0] < 255 { addPt(255, Double(pts[n - 1][1])) }
        return path
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.canvasBg.setFill()
        bounds.fill()

        // 4x4 ACR Grid
        Theme.line.setStroke()
        for i in 0...4 {
            let pos = Self.pad + Self.plotSize * CGFloat(i) / 4.0
            let h = NSBezierPath()
            h.move(to: NSPoint(x: Self.pad, y: pos))
            h.line(to: NSPoint(x: Self.pad + Self.plotSize, y: pos))
            h.lineWidth = 1
            h.stroke()
            let v = NSBezierPath()
            v.move(to: NSPoint(x: pos, y: Self.pad))
            v.line(to: NSPoint(x: pos, y: Self.pad + Self.plotSize))
            v.lineWidth = 1
            v.stroke()
        }

        // Diagonal baseline
        let diag = NSBezierPath()
        diag.move(to: NSPoint(x: Self.pad, y: Self.pad + Self.plotSize))
        diag.line(to: NSPoint(x: Self.pad + Self.plotSize, y: Self.pad))
        diag.setLineDash([3, 4], count: 2, phase: 0)
        Theme.dim.withAlphaComponent(0.45).setStroke()
        diag.lineWidth = 1
        diag.stroke()

        let pts = editablePoints()
        var drawPts = pts
        if removingPoint && activeIndex > 0 && activeIndex < drawPts.count - 1 {
            drawPts.remove(at: activeIndex)
        }
        let sp = Self.splinePath(drawPts)
        Theme.porcelain.setStroke()
        sp.lineWidth = 2.0
        sp.stroke()

        for j in 0..<pts.count {
            if removingPoint && j == activeIndex { continue }
            let isSel = (j == activeIndex)
            let isEnd = (j == 0 || j == pts.count - 1)
            let r: CGFloat = isSel ? 5.5 : (isEnd ? 3.5 : 4.5)
            let cx = Self.pad + CGFloat(pts[j][0])
            let cy = Self.pad + CGFloat(255 - pts[j][1])
            let knob = NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            (isSel ? Theme.porcelain : (isEnd ? Theme.canvasBg : Theme.porcelain)).setFill()
            knob.fill()
            (isEnd ? Theme.porcelain : Theme.canvasBg).setStroke()
            knob.lineWidth = 1.5
            knob.stroke()
        }
    }
}
