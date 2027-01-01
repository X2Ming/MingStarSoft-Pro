// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

final class ViewportView: NSView {
    var rangeMode = -1, rangeStep = 0
    var rangeOwner = ""
    var rangeGuide: StarRangeGuide?
    var rangePreviousStatus: String?
    var localRange = false, rangeSettling = false
    var rangeChanging = false
    var rangeValues: [Float] = []
    var rangeImage: CGImage?
    var rangeImageKey: [Double] = []
    let rangeFade = MotionValue()

    // Images
    var afterImage: CGImage? { didSet { needsDisplay = true } }
    var beforeImage: CGImage? { didSet { needsDisplay = true } }
    var preBoostImage: CGImage? { didSet { needsDisplay = true } }
    var preSoftImage: CGImage? { didSet { needsDisplay = true } }
    var maskImage: CGImage? { didSet { needsDisplay = true } }
    var liveImage: CGImage? { didSet { needsDisplay = true } }
    var liveRectNative: CGRect = .zero

    // State synced from controller
    var sourceWidth: Int = 0
    var sourceHeight: Int = 0
    var divisor: Int = 1
    var zoom: Double = 1.0
    var panX: Double = 0.0
    var panY: Double = 0.0
    var viewMode: Int = 0          // 0 = After, 1 = Before, 2 = Split
    var splitRatio: Double = 0.5
    var comparing: Bool = false
    var activeCompareStage: Int = 0 // 0 = before, 1 = preBoost, 2 = preSoft
    var maskVisible: Bool = false
    var showStarHits: Bool = false
    var showLiveCurveOrSoft: Bool = false

    // U Point overlay data
    var uPointModeActive: Bool = false
    var uPointShowOverlay: Bool = true
    var uPointAddKind: String? = nil
    var activeMasks: [LocalMask] = []
    var activeMaskId: String? = nil
    var isBusyIo: Bool = false

    // StarMarks data (hold M)
    var starMarksValues: [Float]? = nil
    var starMarksLabel: String = ""

    // Gesture state
    private(set) var draggingPan: Bool = false
    private(set) var draggingSplit: Bool = false
    private(set) var draggingUPoint: Bool = false
    private var uPointDragMoved: Bool = false
    private var uPointDragAction: String = ""
    private var uPointDragStartSrc: NSPoint = .zero
    private var uPointDragSnapshot: LocalMask? = nil
    private var dragStartScreen: NSPoint = .zero
    private var panStartX: Double = 0
    private var panStartY: Double = 0
    private var tracking: NSTrackingArea?

    // Callbacks
    var onTransformChanged: (() -> Void)?
    var onPanStateChanged: ((Bool) -> Void)?
    var onAddUPointAt: ((String, Double, Double, Bool) -> Void)?
    var onSelectUPoint: ((String) -> Void)?
    var onUPointDragStart: (() -> Void)?
    var onUPointDragging: ((LocalMask, String) -> Void)?
    var onUPointDragEnd: ((LocalMask?, LocalMask?, String, Bool, Bool) -> Void)? // (mask, snap, action, moved, commit)
    var onRightClickSource: ((NSPoint, NSPoint) -> Void)? // (viewPoint, sourcePx)
    var onDismissNativeInspect: (() -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    // MARK: - Drag & Drop (.msf / .starsoft / .tif)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isBusyIo else { return [] }
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isBusyIo else { return false }
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty {
            onDropFiles?(urls)
            return true
        }
        return false
    }

    // MARK: - Coordinate Math (Exact ARCHITECTURE-0.9.md parity)

    func uPointScale() -> Double { zoom / Double(max(1, divisor)) }

    func screenToSourcePx(_ pt: NSPoint) -> NSPoint {
        let s = uPointScale()
        return NSPoint(x: (Double(pt.x) - panX) / s, y: (Double(pt.y) - panY) / s)
    }

    func sourcePxToScreen(_ sx: Double, _ sy: Double) -> NSPoint {
        let s = uPointScale()
        return NSPoint(x: sx * s + panX, y: sy * s + panY)
    }

    private func localInMask(_ pt: NSPoint, cx: Double, cy: Double, angle: Double) -> NSPoint {
        let dx = Double(pt.x) - cx, dy = Double(pt.y) - cy
        let c = cos(angle), s = sin(angle)
        return NSPoint(x: dx * c + dy * s, y: dy * c - dx * s)
    }

    private func alongMask(cx: Double, cy: Double, theta: Double, dist: Double) -> NSPoint {
        NSPoint(x: cx + cos(theta) * dist, y: cy + sin(theta) * dist)
    }

    private func ellipsePerpDist(_ q: NSPoint, a: Double, b: Double) -> Double {
        if a < 1e-3 || b < 1e-3 { return 1e9 }
        let nx = Double(q.x) / a, ny = Double(q.y) / b
        let r = hypot(nx, ny)
        if r < 1e-6 { return min(a, b) }
        let grad = hypot(nx / a, ny / b)
        return grad > 1e-9 ? abs(r - 1.0) * r / grad : min(a, b)
    }

    private func activeMask() -> LocalMask? {
        guard !activeMasks.isEmpty else { return nil }
        if let id = activeMaskId, let found = activeMasks.first(where: { $0.id == id }) { return found }
        return activeMasks.first
    }

    func fitViewport() {
        guard let img = afterImage, bounds.width > 10, bounds.height > 10 else { return }
        let pw = Double(img.width), ph = Double(img.height)
        let zx = (Double(bounds.width) - 20.0) / pw
        let zy = (Double(bounds.height) - 72.0) / ph
        zoom = max(0.05, min(1.0, min(zx, zy)))
        panX = (Double(bounds.width) - pw * zoom) * 0.5
        panY = (Double(bounds.height) - 48.0 - ph * zoom) * 0.5
        needsDisplay = true
        onTransformChanged?()
    }

    func setZoomCentered(_ newZoom: Double) {
        zoomAt(point: NSPoint(x: bounds.width * 0.5, y: bounds.height * 0.5), newZoom: newZoom)
    }

    func zoomAt(point: NSPoint, newZoom: Double) {
        guard afterImage != nil else { return }
        let clamped = max(0.05, min(8.0, newZoom))
        let ix = (Double(point.x) - panX) / zoom
        let iy = (Double(point.y) - panY) / zoom
        zoom = clamped
        panX = Double(point.x) - ix * zoom
        panY = Double(point.y) - iy * zoom
        needsDisplay = true
        onTransformChanged?()
    }

    func centerOnPreviewPoint(_ pt: NSPoint) {
        guard afterImage != nil else { return }
        if zoom < 1.5 { zoom = 2.0 }
        panX = Double(bounds.width) * 0.5 - Double(pt.x) * zoom
        panY = Double(bounds.height) * 0.5 - Double(pt.y) * zoom
        needsDisplay = true
        onTransformChanged?()
    }

    func getVisibleNativeRect() -> [Int] {
        guard let img = afterImage, sourceWidth > 0, sourceHeight > 0, bounds.width >= 10 else {
            return [0, 0, max(1, sourceWidth), max(1, sourceHeight)]
        }
        let vx0 = max(0.0, (0.0 - panX) / zoom) * Double(divisor)
        let vy0 = max(0.0, (0.0 - panY) / zoom) * Double(divisor)
        let vx1 = min(Double(img.width), (Double(bounds.width) - panX) / zoom) * Double(divisor)
        let vy1 = min(Double(img.height), (Double(bounds.height) - panY) / zoom) * Double(divisor)
        let rx = max(0, min(sourceWidth - 1, Int(floor(vx0))))
        let ry = max(0, min(sourceHeight - 1, Int(floor(vy0))))
        let rw = max(1, min(sourceWidth - rx, Int(ceil(vx1 - Double(rx)))))
        let rh = max(1, min(sourceHeight - ry, Int(ceil(vy1 - Double(ry)))))
        return [rx, ry, rw, rh]
    }

    // MARK: - U Point Hit Testing

    private func hitTestMask(_ screenPos: NSPoint, mask m: LocalMask?, alt: Bool) -> String {
        guard let m = m, sourceWidth > 0, sourceHeight > 0 else { return "" }
        let s = uPointScale()
        let w = Double(sourceWidth), h = Double(sourceHeight), unit = min(w, h)
        let cxS = m.cx * w * s + panX
        let cyS = m.cy * h * s + panY
        let rxS = m.rx * unit * s
        let ryS = m.ry * unit * s
        let gapS = m.gap * unit * s

        let span = m.kind == "line" ? gapS : min(rxS, ryS)
        if hypot(Double(screenPos.x) - cxS, Double(screenPos.y) - cyS) <= min(10.5, max(2.0, span * 0.5)) { return "move" }

        let q = localInMask(screenPos, cx: cxS, cy: cyS, angle: m.angle)
        if m.kind == "line" {
            let ah = alongMask(cx: cxS, cy: cyS, theta: m.angle - .pi * 0.5, dist: gapS)
            if hypot(Double(screenPos.x - ah.x), Double(screenPos.y - ah.y)) <= 11.5 { return "angle" }
            if abs(Double(q.y) + gapS) <= 7.0 { return "gap" }
            if abs(Double(q.y)) <= 7.0 { return "move" }
            return ""
        }

        let handles: [(NSPoint, String)] = [
            (alongMask(cx: cxS, cy: cyS, theta: m.angle, dist: rxS), "east"),
            (alongMask(cx: cxS, cy: cyS, theta: m.angle + .pi * 0.5, dist: ryS), "south"),
            (alongMask(cx: cxS, cy: cyS, theta: m.angle + .pi, dist: rxS), "west"),
            (alongMask(cx: cxS, cy: cyS, theta: m.angle - .pi * 0.5, dist: ryS), "north")
        ]
        var tol = min(10.5, max(6.0, 0.34 * min(rxS, ryS)))
        var nearest = ""
        for (hp, name) in handles {
            let d = hypot(Double(screenPos.x - hp.x), Double(screenPos.y - hp.y))
            if d <= tol { nearest = name; tol = d }
        }
        if !nearest.isEmpty { return nearest }
        if ellipsePerpDist(q, a: rxS, b: ryS) <= 7.5 { return alt ? "rotate" : "uniform" }
        let inner = 1.0 - uClamp(Double(m.df), 0, 100) / 100.0
        if m.df > 0 && inner > 0.03 && ellipsePerpDist(q, a: rxS * inner, b: ryS * inner) <= 6.5 { return "diffusion" }
        return ""
    }

    private var uPointHandlesVisible: Bool {
        !showStarHits && uPointModeActive && uPointShowOverlay && !activeMasks.isEmpty
            && !draggingPan && !(comparing && !draggingUPoint) && viewMode != 1
    }

    // The selected mask draws handles. Other masks expose only their pins.
    private func uPointTarget(at pos: NSPoint, alt: Bool) -> (LocalMask, String)? {
        guard uPointHandlesVisible, let active = activeMask() else { return nil }
        var hit = hitTestMask(pos, mask: active, alt: alt)
        switch hit {
        case "east", "west", "north", "south", "angle": return (active, hit)
        default: break
        }
        let s = uPointScale(), w = Double(sourceWidth) * s, h = Double(sourceHeight) * s
        let x = Double(pos.x) - panX, y = Double(pos.y) - panY
        var target = active
        var best = hit == "move" ? min(12.0, hypot(x - active.cx * w, y - active.cy * h)) : 12.0
        for m in activeMasks.reversed() where m.id != active.id {
            let d = hypot(x - m.cx * w, y - m.cy * h)
            if d >= best { continue }
            best = d
            target = m
            hit = "move"
        }
        return hit.isEmpty ? nil : (target, hit)
    }

    // MARK: - Pointer & Scroll Input

    override func scrollWheel(with event: NSEvent) {
        guard afterImage != nil else { return }
        let pos = convert(event.locationInWindow, from: nil)
        let dy = event.scrollingDeltaY
        if abs(dy) < 0.01 { return }
        onDismissNativeInspect?()
        let factor = event.hasPreciseScrollingDeltas ? exp(Double(dy) * 0.012) : (dy > 0 ? 1.25 : 0.8)
        zoomAt(point: pos, newZoom: zoom * factor)
    }

    override func magnify(with event: NSEvent) {
        guard afterImage != nil else { return }
        let pos = convert(event.locationInWindow, from: nil)
        onDismissNativeInspect?()
        zoomAt(point: pos, newZoom: zoom * (1.0 + Double(event.magnification)))
    }

    override func mouseMoved(with event: NSEvent) {
        guard !draggingSplit && !draggingPan && !draggingUPoint else { return }
        let pos = convert(event.locationInWindow, from: nil)
        updateHoverCursor(at: pos, modifiers: event.modifierFlags)
    }

    private func updateHoverCursor(at pos: NSPoint, modifiers: NSEvent.ModifierFlags) {
        if viewMode == 2 && !comparing && uPointAddKind == nil && abs(Double(pos.x) - Double(bounds.width) * splitRatio) <= 18 {
            NSCursor.resizeLeftRight.set()
            return
        }
        guard uPointModeActive else { NSCursor.openHand.set(); return }
        guard let (mask, hit) = uPointTarget(at: pos, alt: modifiers.contains(.option)) else {
            (uPointAddKind == nil ? NSCursor.openHand : NSCursor.crosshair).set()
            return
        }
        switch hit {
        case "move", "angle": NSCursor.closedHand.set()
        case "rotate": NSCursor.crosshair.set()
        case "east", "west": NSCursor.resizeLeftRight.set()
        case "north", "south", "gap": NSCursor.resizeUpDown.set()
        case "uniform", "diffusion":
            let dx = Double(pos.x) - panX - mask.cx * Double(sourceWidth) * uPointScale()
            let dy = Double(pos.y) - panY - mask.cy * Double(sourceHeight) * uPointScale()
            (abs(dx) >= abs(dy) ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
        default: NSCursor.openHand.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard afterImage != nil else { return }
        onDismissNativeInspect?()
        let pos = convert(event.locationInWindow, from: nil)

        if viewMode == 2 && !comparing && uPointAddKind == nil && abs(Double(pos.x) - Double(bounds.width) * splitRatio) <= 20 {
            draggingSplit = true
            return
        }
        guard !isBusyIo else { return }

        if tryBeginUPointGesture(at: pos, modifiers: event.modifierFlags) { return }

        draggingPan = true
        dragStartScreen = pos
        panStartX = panX
        panStartY = panY
        NSCursor.closedHand.set()
        onPanStateChanged?(true)
        needsDisplay = true
    }

    private func tryBeginUPointGesture(at pos: NSPoint, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard uPointModeActive else { return false }
        if let (mask, action) = uPointTarget(at: pos, alt: modifiers.contains(.option)) {
            if activeMask()?.id != mask.id { onSelectUPoint?(mask.id) }
            beginUPointDrag(mask: mask, action: modifiers.contains(.control) ? "sample" : action, at: pos)
            return true
        }
        if let kind = uPointAddKind {
            let src = screenToSourcePx(pos)
            guard src.x >= 0, src.y >= 0, src.x < CGFloat(sourceWidth), src.y < CGFloat(sourceHeight) else { return true }
            let cx = uClamp(Double(src.x) / Double(max(1, sourceWidth)), 0.0, 1.0)
            let cy = uClamp(Double(src.y) / Double(max(1, sourceHeight)), 0.0, 1.0)
            onAddUPointAt?(kind, cx, cy, modifiers.contains(.option))
            return true
        }
        return false
    }

    private func beginUPointDrag(mask: LocalMask, action: String, at pos: NSPoint) {
        draggingUPoint = true
        uPointDragMoved = false
        uPointDragAction = action
        uPointDragStartSrc = screenToSourcePx(pos)
        uPointDragSnapshot = mask.clone()
        onUPointDragStart?()
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let pos = convert(event.locationInWindow, from: nil)
        if draggingSplit {
            splitRatio = uClamp(Double(pos.x) / max(1.0, Double(bounds.width)), 0.05, 0.95)
            needsDisplay = true
            return
        }
        if draggingUPoint {
            updateUPointDrag(at: pos)
            return
        }
        if draggingPan {
            panX = panStartX + Double(pos.x - dragStartScreen.x)
            panY = panStartY + Double(pos.y - dragStartScreen.y)
            needsDisplay = true
            onTransformChanged?()
        }
    }

    private func updateUPointDrag(at screenPos: NSPoint) {
        guard draggingUPoint, let snap = uPointDragSnapshot, let m = activeMask(), sourceWidth > 0, sourceHeight > 0 else { return }
        let cur = screenToSourcePx(screenPos)
        let start = uPointDragStartSrc
        if abs(cur.x - start.x) > 0.1 || abs(cur.y - start.y) > 0.1 { uPointDragMoved = true }

        let w = Double(sourceWidth), h = Double(sourceHeight), unit = min(w, h)
        let minPx = unit * 0.0005, maxPx = unit * 3.0
        let sx = snap.cx * w, sy = snap.cy * h
        let rxPx = snap.rx * unit, ryPx = snap.ry * unit, gapPx = snap.gap * unit

        switch uPointDragAction {
        case "sample":
            m.sx = uClamp(Double(cur.x) / w, 0, 1)
            m.sy = uClamp(Double(cur.y) / h, 0, 1)
            m.anchor = nil
        case "move":
            m.cx = uClamp((sx + Double(cur.x - start.x)) / w, 0, 1)
            m.cy = uClamp((sy + Double(cur.y - start.y)) / h, 0, 1)
        case "rotate":
            let a1 = atan2(Double(cur.y) - sy, Double(cur.x) - sx)
            let a0 = atan2(Double(start.y) - sy, Double(start.x) - sx)
            var a = snap.angle + (a1 - a0)
            while a > .pi { a -= 2 * .pi }
            while a < -.pi { a += 2 * .pi }
            m.angle = a
        default:
            let q = localInMask(cur, cx: sx, cy: sy, angle: snap.angle)
            let z = localInMask(start, cx: sx, cy: sy, angle: snap.angle)
            if uPointDragAction == "diffusion" {
                let rq = hypot(Double(q.x) / rxPx, Double(q.y) / ryPx)
                let rz = hypot(Double(z.x) / rxPx, Double(z.y) / ryPx)
                m.df = Int(uClamp(Double(snap.df) - 100.0 * (rq - rz), 0, 100).rounded())
            } else if uPointDragAction == "angle" {
                let ep = alongMask(cx: sx, cy: sy, theta: snap.angle - .pi * 0.5, dist: gapPx)
                let tx = Double(ep.x + cur.x - start.x), ty = Double(ep.y + cur.y - start.y)
                m.gap = uClamp(hypot(tx - sx, ty - sy), minPx, maxPx) / unit
                var a = atan2(ty - sy, tx - sx) + .pi * 0.5
                while a > .pi { a -= 2 * .pi }
                while a < -.pi { a += 2 * .pi }
                m.angle = a
            } else if uPointDragAction == "gap" {
                m.gap = uClamp(gapPx - Double(q.y - z.y), minPx, maxPx) / unit
            } else if uPointDragAction == "east" || uPointDragAction == "west" {
                let dir = (uPointDragAction == "east") ? 1.0 : -1.0
                m.rx = uClamp(rxPx + Double(q.x - z.x) * dir, minPx, maxPx) / unit
            } else if uPointDragAction == "north" || uPointDragAction == "south" {
                let dir = (uPointDragAction == "south") ? 1.0 : -1.0
                m.ry = uClamp(ryPx + Double(q.y - z.y) * dir, minPx, maxPx) / unit
            } else if uPointDragAction == "uniform" {
                let rz = hypot(Double(z.x) / rxPx, Double(z.y) / ryPx)
                let rq = hypot(Double(q.x) / rxPx, Double(q.y) / ryPx)
                let factor = rq / max(1e-6, rz)
                let k = uClamp(factor, minPx / min(rxPx, ryPx), maxPx / max(rxPx, ryPx))
                m.rx = (rxPx * k) / unit
                m.ry = (ryPx * k) / unit
            }
        }
        onUPointDragging?(m, uPointDragAction)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if draggingUPoint {
            finishUPointDrag(commit: true)
            return
        }
        finishPan()
    }

    func finishUPointDrag(commit: Bool) {
        guard draggingUPoint else { return }
        let snap = uPointDragSnapshot
        let action = uPointDragAction
        let moved = uPointDragMoved
        let m = activeMask()
        draggingUPoint = false
        uPointDragMoved = false
        uPointDragAction = ""
        uPointDragSnapshot = nil
        if !commit, let m = m, let snap = snap {
            m.cx = snap.cx; m.cy = snap.cy; m.rx = snap.rx; m.ry = snap.ry
            m.gap = snap.gap; m.angle = snap.angle; m.df = snap.df
            m.anchor = snap.anchor; m.sx = snap.sx; m.sy = snap.sy; m.source = snap.source
        }
        onUPointDragEnd?(m, snap, action, moved, commit)
        needsDisplay = true
    }

    func finishPan() {
        guard draggingPan || draggingSplit else { return }
        let wasPan = draggingPan
        draggingPan = false
        draggingSplit = false
        NSCursor.arrow.set()
        if wasPan { onPanStateChanged?(false) }
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        guard afterImage != nil, !draggingPan, !draggingUPoint, !isBusyIo else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let src = screenToSourcePx(pt)
        onRightClickSource?(pt, src)
    }

    // MARK: - Drawing

    func drawCGImageFlipped(_ img: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.interpolationQuality = zoom >= 2.0 ? .none : .high
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: rect)
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        Theme.canvasBg.setFill()
        bounds.fill()

        guard let afterImg = afterImage else { return }
        let imgRect = CGRect(x: panX, y: panY, width: Double(afterImg.width) * zoom, height: Double(afterImg.height) * zoom)

        let compareImg: CGImage?
        switch activeCompareStage {
        case 2: compareImg = preSoftImage ?? afterImg
        case 1: compareImg = preBoostImage ?? beforeImage ?? afterImg
        default: compareImg = beforeImage ?? afterImg
        }

        if comparing || viewMode == 1 {
            if let img = compareImg {
                drawCGImageFlipped(img, in: imgRect, ctx: ctx)
            }
        } else if viewMode == 0 {
            if maskVisible && !showStarHits, let mImg = maskImage {
                drawCGImageFlipped(mImg, in: imgRect, ctx: ctx)
            } else {
                drawCGImageFlipped(afterImg, in: imgRect, ctx: ctx)
                if showLiveCurveOrSoft, let lImg = liveImage, liveRectNative.width > 0 {
                    let s = uPointScale()
                    let lr = CGRect(
                        x: panX + Double(liveRectNative.minX) * s,
                        y: panY + Double(liveRectNative.minY) * s,
                        width: Double(liveRectNative.width) * s,
                        height: Double(liveRectNative.height) * s
                    )
                    drawCGImageFlipped(lImg, in: lr, ctx: ctx)
                }
            }
        } else {
            // Split view (viewMode == 2)
            let splitX = bounds.width * CGFloat(splitRatio)
            drawCGImageFlipped(afterImg, in: imgRect, ctx: ctx)
            if showLiveCurveOrSoft, let lImg = liveImage, liveRectNative.width > 0 {
                let s = uPointScale()
                let lr = CGRect(
                    x: panX + Double(liveRectNative.minX) * s,
                    y: panY + Double(liveRectNative.minY) * s,
                    width: Double(liveRectNative.width) * s,
                    height: Double(liveRectNative.height) * s
                )
                drawCGImageFlipped(lImg, in: lr, ctx: ctx)
            }
            if let bImg = compareImg {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: 0, width: splitX, height: bounds.height))
                drawCGImageFlipped(bImg, in: imgRect, ctx: ctx)
                ctx.restoreGState()
            }
            drawSplitChrome(splitX: splitX, ctx: ctx)
        }

        drawRankedStars(ctx)
        // StarMarks overlay (hold M)
        if showStarHits, let vals = starMarksValues {
            drawStarMarks(vals, ctx: ctx)
        } else if uPointHandlesVisible {
            drawUPointOverlay(ctx: ctx)
        }
    }

    private func drawSplitChrome(splitX: CGFloat, ctx: CGContext) {
        // Vertical line
        Theme.porcelain.withAlphaComponent(0.65).setFill()
        NSRect(x: splitX - 0.75, y: 0, width: 1.5, height: bounds.height).fill()

        // Center circular grip ‹ ›
        let grip = NSRect(x: splitX - 19.5, y: bounds.midY - 17, width: 39, height: 34)
        let gp = NSBezierPath(roundedRect: grip, xRadius: 17, yRadius: 17)
        Theme.rgb(20, 21, 25, 0.88).setFill()
        gp.fill()
        Theme.muted.setStroke()
        gp.lineWidth = 0.75
        gp.stroke()
        let gripAttrs: [NSAttributedString.Key: Any] = [.font: Theme.uiFont(14, weight: .semibold), .foregroundColor: Theme.porcelain]
        let gsz = ("‹  ›" as NSString).size(withAttributes: gripAttrs)
        ("‹  ›" as NSString).draw(at: NSPoint(x: grip.midX - gsz.width * 0.5, y: grip.midY - gsz.height * 0.5 - 1), withAttributes: gripAttrs)

        // Bottom-left / Bottom-right legends
        drawLegendBadge("原图", at: NSPoint(x: 15, y: bounds.height - 44))
        drawLegendBadge("处理后", at: NSPoint(x: bounds.width - 74, y: bounds.height - 44))
    }

    private func drawLegendBadge(_ text: String, at origin: NSPoint) {
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.uiFont(12, weight: .semibold), .foregroundColor: Theme.porcelain]
        let sz = (text as NSString).size(withAttributes: attrs)
        let rect = NSRect(x: origin.x, y: origin.y, width: sz.width + 20, height: 26)
        let p = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        Theme.rgb(20, 21, 25, 0.86).setFill()
        p.fill()
        Theme.muted.withAlphaComponent(0.55).setStroke()
        p.lineWidth = 0.5
        p.stroke()
        (text as NSString).draw(at: NSPoint(x: rect.minX + 10, y: rect.midY - sz.height * 0.5), withAttributes: attrs)
    }

    private func drawStarMarks(_ values: [Float], ctx: CGContext) {
        Theme.rgb(0, 0, 0, 0.37).setFill()
        bounds.fill()
        let s = uPointScale()
        var shown = 0
        var i = 0
        while i + 4 < values.count && shown < 1200 {
            let x = (Double(values[i]) + 0.5) * s + panX
            let y = (Double(values[i + 1]) + 0.5) * s + panY
            let r = max(3.5, min(42.0, Double(values[i + 2]) * s + 3.0))
            if x + r >= 0 && y + r >= 0 && x - r <= Double(bounds.width) && y - r <= Double(bounds.height) {
                let weight = Double(values[i + 3])
                let alpha = CGFloat(min(1.0, max(0.24, 0.24 + weight * 0.76)))
                let rect = NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                let ring = NSBezierPath(ovalIn: rect)
                NSColor.black.setStroke()
                ring.lineWidth = 3.25
                ring.stroke()
                Theme.porcelain.withAlphaComponent(alpha).setStroke()
                ring.lineWidth = 1.25
                ring.stroke()
                if values[i + 4] > 0 {
                    let bar = NSBezierPath()
                    bar.move(to: NSPoint(x: x - 3, y: y))
                    bar.line(to: NSPoint(x: x + 3, y: y))
                    Theme.porcelain.setStroke()
                    bar.lineWidth = 1.3
                    bar.stroke()
                }
                if values.count <= 75 || (s >= 0.75 && shown < 48) {
                    let pct = String(format: "%.1f%%", weight * 100.0).replacingOccurrences(of: ".0%", with: "%")
                    let attrs: [NSAttributedString.Key: Any] = [.font: Theme.monoFont(10.5), .foregroundColor: NSColor.white]
                    let sz = (pct as NSString).size(withAttributes: attrs)
                    let left = x + r + 3
                    NSColor.black.withAlphaComponent(0.82).setFill()
                    NSRect(x: left, y: y - 8, width: sz.width + 6, height: 16).fill()
                    (pct as NSString).draw(at: NSPoint(x: left + 3, y: y - 7), withAttributes: attrs)
                }
                shown += 1
            }
            i += 5
        }
        let banner = "\(starMarksLabel)    ·    \(values.count / 5) 颗    ·    越亮权重越高    M 松开恢复"
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.uiFont(12, weight: .medium), .foregroundColor: NSColor.white]
        let sz = (banner as NSString).size(withAttributes: attrs)
        let bx = max(8, (bounds.width - sz.width) * 0.5)
        let pill = NSBezierPath(roundedRect: NSRect(x: bx - 10, y: 12, width: sz.width + 20, height: 28), xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.88).setFill()
        pill.fill()
        (banner as NSString).draw(at: NSPoint(x: bx, y: 18), withAttributes: attrs)
    }

    private func drawUPointOverlay(ctx: CGContext) {
        let s = uPointScale()
        let w = Double(sourceWidth), h = Double(sourceHeight), unit = min(w, h)
        let span = max(400.0, Double(max(bounds.width, bounds.height)) * 1.6)
        let active = activeMask()

        let darkStroke = Theme.rgb(0x10, 0x10, 0x10, 0.91)
        let lightStroke = Theme.rgb(0xF4, 0xF4, 0xF1, 0.95)
        let exclStroke = Theme.rgb(0xB8, 0xB8, 0xB2, 0.88)
        let dimFill = Theme.rgb(0x8A, 0x8A, 0x85, 0.72)

        // 1. Inactive pins
        for m in activeMasks {
            if let a = active, a.id == m.id { continue }
            let cxS = m.cx * w * s + panX
            let cyS = m.cy * h * s + panY
            drawDot(cx: cxS, cy: cyS, r: 4.5, fill: m.on ? (m.polarity == "exclude" ? Theme.mod2 : lightStroke) : dimFill, stroke: darkStroke, lineWidth: 1.5, alpha: 1.0)
        }

        // 2. Active control point or line
        guard let active = active else { return }
        let acx = active.cx * w * s + panX
        let acy = active.cy * h * s + panY
        let topColor = active.polarity == "exclude" ? exclStroke : lightStroke
        let alpha: CGFloat = active.on ? 1.0 : 0.45

        if active.kind == "point" {
            let rxS = max(3.0, active.rx * unit * s)
            let ryS = max(3.0, active.ry * unit * s)
            drawRotatedEllipse(ctx: ctx, cx: acx, cy: acy, rx: rxS, ry: ryS, angle: active.angle, stroke: darkStroke, lineWidth: 2.6, dash: nil, alpha: alpha)
            drawRotatedEllipse(ctx: ctx, cx: acx, cy: acy, rx: rxS, ry: ryS, angle: active.angle, stroke: topColor, lineWidth: 1.25, dash: active.polarity == "exclude" ? [8, 4] : nil, alpha: alpha)

            let inner = 1.0 - uClamp(Double(active.df), 0, 100) / 100.0
            if active.df > 0 && inner > 0.03 {
                drawRotatedEllipse(ctx: ctx, cx: acx, cy: acy, rx: rxS * inner, ry: ryS * inner, angle: active.angle, stroke: darkStroke.withAlphaComponent(0.72), lineWidth: 2.2, dash: nil, alpha: alpha)
                drawRotatedEllipse(ctx: ctx, cx: acx, cy: acy, rx: rxS * inner, ry: ryS * inner, angle: active.angle, stroke: NSColor.white.withAlphaComponent(0.91), lineWidth: 1.35, dash: [5, 5], alpha: alpha)
            }

            let handles = [
                alongMask(cx: acx, cy: acy, theta: active.angle, dist: rxS),
                alongMask(cx: acx, cy: acy, theta: active.angle + .pi * 0.5, dist: ryS),
                alongMask(cx: acx, cy: acy, theta: active.angle + .pi, dist: rxS),
                alongMask(cx: acx, cy: acy, theta: active.angle - .pi * 0.5, dist: ryS)
            ]
            for hp in handles {
                drawDot(cx: Double(hp.x), cy: Double(hp.y), r: 4.2, fill: topColor, stroke: darkStroke, lineWidth: 1.4, alpha: alpha)
            }
        } else {
            let gapS = max(4.0, active.gap * unit * s)
            let c = cos(active.angle), sn = sin(active.angle)
            drawLine(x1: acx - c * span, y1: acy - sn * span, x2: acx + c * span, y2: acy + sn * span, stroke: darkStroke, lineWidth: 2.5, dash: nil, alpha: alpha)
            drawLine(x1: acx - c * span, y1: acy - sn * span, x2: acx + c * span, y2: acy + sn * span, stroke: topColor, lineWidth: 1.4, dash: [6, 5], alpha: alpha)

            let ah = alongMask(cx: acx, cy: acy, theta: active.angle - .pi * 0.5, dist: gapS)
            drawLine(x1: Double(ah.x) - c * span, y1: Double(ah.y) - sn * span, x2: Double(ah.x) + c * span, y2: Double(ah.y) + sn * span, stroke: darkStroke, lineWidth: 2.5, dash: nil, alpha: alpha)
            drawLine(x1: Double(ah.x) - c * span, y1: Double(ah.y) - sn * span, x2: Double(ah.x) + c * span, y2: Double(ah.y) + sn * span, stroke: topColor, lineWidth: 1.25, dash: nil, alpha: alpha)
            drawLine(x1: acx, y1: acy, x2: Double(ah.x), y2: Double(ah.y), stroke: Theme.porcelain.withAlphaComponent(0.45), lineWidth: 1.0, dash: [3, 3], alpha: alpha)
            drawDot(cx: Double(ah.x), cy: Double(ah.y), r: 4.6, fill: topColor, stroke: darkStroke, lineWidth: 1.4, alpha: alpha)
        }

        // Independent sample point connector & dot
        if let sx = active.sx, let sy = active.sy {
            let sp = sourcePxToScreen(sx * w, sy * h)
            drawLine(x1: acx, y1: acy, x2: Double(sp.x), y2: Double(sp.y), stroke: lightStroke, lineWidth: 1.0, dash: [3, 4], alpha: 0.8)
            drawDot(cx: Double(sp.x), cy: Double(sp.y), r: 4.5, fill: Theme.mod, stroke: lightStroke, lineWidth: 1.5, alpha: 1.0)
        }

        // Center anchor bullseye
        drawDot(cx: acx, cy: acy, r: 5.5, fill: active.polarity == "exclude" ? Theme.mod : topColor, stroke: darkStroke, lineWidth: 1.6, alpha: alpha)
        if active.polarity == "exclude" {
            drawLine(x1: acx - 2.6, y1: acy, x2: acx + 2.6, y2: acy, stroke: topColor, lineWidth: 1.4, dash: nil, alpha: alpha)
        }
    }

    private func drawRotatedEllipse(ctx: CGContext, cx: Double, cy: Double, rx: Double, ry: Double, angle: Double, stroke: NSColor, lineWidth: CGFloat, dash: [CGFloat]?, alpha: CGFloat) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.translateBy(x: CGFloat(cx), y: CGFloat(cy))
        ctx.rotate(by: CGFloat(angle))
        let path = NSBezierPath(ovalIn: NSRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        if let d = dash { path.setLineDash(d, count: d.count, phase: 0) }
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
        ctx.restoreGState()
    }

    private func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, stroke: NSColor, lineWidth: CGFloat, dash: [CGFloat]?, alpha: CGFloat) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x1, y: y1))
        p.line(to: NSPoint(x: x2, y: y2))
        if let d = dash { p.setLineDash(d, count: d.count, phase: 0) }
        stroke.withAlphaComponent(stroke.alphaComponent * alpha).setStroke()
        p.lineWidth = lineWidth
        p.stroke()
    }

    private func drawDot(cx: Double, cy: Double, r: Double, fill: NSColor, stroke: NSColor, lineWidth: CGFloat, alpha: CGFloat) {
        let p = NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        fill.withAlphaComponent(fill.alphaComponent * alpha).setFill()
        p.fill()
        stroke.withAlphaComponent(stroke.alphaComponent * alpha).setStroke()
        p.lineWidth = lineWidth
        p.stroke()
    }
}
