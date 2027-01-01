// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

// MARK: - Obsidian x Porcelain High-Contrast Darkroom Palette (Exact match to Windows 0.9.1)

enum Theme {
    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1.0) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: a)
    }

    static let shell      = rgb(0x0A, 0x0A, 0x0D)
    static let canvasBg   = rgb(0x09, 0x09, 0x0B)
    static let track      = rgb(0x0D, 0x0D, 0x10)
    static let mod        = rgb(0x13, 0x13, 0x17)
    static let mod2       = rgb(0x1A, 0x1A, 0x20)
    static let modHi      = rgb(0x25, 0x25, 0x2E)
    static let overlay    = rgb(0x13, 0x13, 0x18, 0.91)
    static let line       = rgb(0xFF, 0xFF, 0xFF, 0.085)
    static let lineHi     = rgb(0xFF, 0xFF, 0xFF, 0.16)
    static let porcelain  = rgb(0xF4, 0xF4, 0xF1)
    static let obsidian   = rgb(0x0E, 0x0E, 0x11)
    static let text       = rgb(0xF4, 0xF4, 0xF1)
    static let muted      = rgb(0x9A, 0x9A, 0xA4)
    static let dim        = rgb(0x63, 0x63, 0x6D)
    static let filterHighlight = rgb(0x26, 0x31, 0x3A)
    static let filterAccent = rgb(0x9E, 0xDF, 0xF5)
    static let mint       = rgb(0x34, 0xD3, 0x99)
    static let mintBg     = rgb(0x19, 0x36, 0x30)
    static let mintText   = rgb(0x65, 0xE6, 0xBD)
    static let dangerBg   = rgb(0x3E, 0x19, 0x1E)
    static let dangerFg   = rgb(0xFF, 0xA4, 0xAA)

    static func uiFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func monoFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func loadBrandIcon() -> NSImage? {
        if let url = AppPaths.resolveAsset("MingStarSoft_Icon_128.png"), let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp?.applicationIconImage
    }
}

// MARK: - Flipped Container & Card Helpers

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

class DarkCardView: NSView {
    var bgColor: NSColor { didSet { needsDisplay = true } }
    var borderColor: NSColor { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat { didSet { needsDisplay = true } }

    init(bg: NSColor = Theme.mod, border: NSColor = Theme.line, radius: CGFloat = 14) {
        self.bgColor = bg
        self.borderColor = border
        self.cornerRadius = radius
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: cornerRadius, yRadius: cornerRadius)
        bgColor.setFill()
        path.fill()
        borderColor.setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

func makeLabel(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular, color: NSColor = Theme.text, mono: Bool = false) -> NSTextField {
    let tf = NSTextField(labelWithString: text)
    tf.font = mono ? Theme.monoFont(size, weight: weight) : Theme.uiFont(size, weight: weight)
    tf.textColor = color
    tf.isEditable = false
    tf.isSelectable = false
    tf.drawsBackground = false
    tf.isBezeled = false
    tf.lineBreakMode = .byTruncatingTail
    return tf
}

func makeWrappingLabel(_ text: String, size: CGFloat = 11.5, color: NSColor = Theme.muted) -> NSTextField {
    let tf = NSTextField(wrappingLabelWithString: text)
    tf.font = Theme.uiFont(size)
    tf.textColor = color
    tf.isEditable = false
    tf.isSelectable = false
    tf.drawsBackground = false
    tf.isBezeled = false
    return tf
}

func makeVStack(spacing: CGFloat = 8, alignment: NSLayoutConstraint.Attribute = .leading) -> NSStackView {
    let sv = NSStackView()
    sv.orientation = .vertical
    sv.alignment = alignment
    sv.spacing = spacing
    sv.translatesAutoresizingMaskIntoConstraints = false
    return sv
}

func makeHStack(spacing: CGFloat = 6, alignment: NSLayoutConstraint.Attribute = .centerY) -> NSStackView {
    let sv = NSStackView()
    sv.orientation = .horizontal
    sv.alignment = alignment
    sv.spacing = spacing
    sv.translatesAutoresizingMaskIntoConstraints = false
    return sv
}

func makeBrandIconView(size: CGFloat) -> NSImageView {
    let iv = NSImageView()
    iv.image = Theme.loadBrandIcon()
    iv.imageScaling = .scaleProportionallyUpOrDown
    iv.wantsLayer = true
    iv.layer?.cornerRadius = size * 0.28
    iv.layer?.masksToBounds = true
    iv.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
        iv.widthAnchor.constraint(equalToConstant: size),
        iv.heightAnchor.constraint(equalToConstant: size)
    ])
    return iv
}

// MARK: - DarkButton (Monochrome Porcelain / Obsidian Button)

final class DarkButton: NSView {
    enum Style {
        case primary     // Porcelain fill + Obsidian bold text
        case secondary   // BrMod2 fill + Text + hairline border
        case chip        // Toggleable chip
        case dock        // Transparent dock button, porcelain when active
        case filterRow   // The stack paints one highlight behind the label, menu and switch
        case danger      // BrDangerBg + BrDangerFg
        case ghost       // Transparent text button
    }

    var title: String { didSet { needsDisplay = true; invalidateIntrinsicContentSize() } }
    var trailingTitle = "" { didSet { needsDisplay = true } }
    var style: Style { didSet { needsDisplay = true } }
    var isActive: Bool = false { didSet { needsDisplay = true } }
    var isEnabled: Bool = true { didSet { needsDisplay = true } }
    var fontSize: CGFloat = 12 { didSet { needsDisplay = true; invalidateIntrinsicContentSize() } }
    var cornerRadius: CGFloat = 8 { didSet { needsDisplay = true } }
    var horizontalPad: CGFloat = 11 { didSet { invalidateIntrinsicContentSize() } }
    var verticalPad: CGFloat = 6 { didSet { invalidateIntrinsicContentSize() } }
    var onClick: (() -> Void)?

    private let hover = MotionValue()
    private let press = MotionValue()
    private var hovered = false {
        didSet { hover.move(from: oldValue ? 1 : 0, to: hovered ? 1 : 0, in: self, duration: 0.12) }
    }
    private var pressed = false {
        didSet { press.move(from: oldValue ? 1 : 0, to: pressed ? 1 : 0, in: self, duration: pressed ? 0.065 : 0.14) }
    }
    private var tracking: NSTrackingArea?

    init(_ title: String, style: Style = .secondary, fontSize: CGFloat = 12, onClick: (() -> Void)? = nil) {
        self.title = title
        self.style = style
        self.fontSize = fontSize
        self.onClick = onClick
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let font = Theme.uiFont(fontSize, weight: (style == .primary || isActive) ? .semibold : .medium)
        let sz = (title as NSString).size(withAttributes: [.font: font])
        return NSSize(width: ceil(sz.width) + horizontalPad * 2, height: ceil(sz.height) + verticalPad * 2)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; pressed = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        let wasPressed = pressed
        pressed = false
        needsDisplay = true
        if wasPressed && inside { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let hot = hover.display(hovered ? 1 : 0)
        let down = press.display(pressed ? 1 : 0)
        let alpha: CGFloat = isEnabled ? 1 - 0.20 * down : 0.34
        if down > 0 {
            let ctx = NSGraphicsContext.current?.cgContext
            ctx?.translateBy(x: bounds.midX, y: bounds.midY)
            ctx?.scaleBy(x: 1 - 0.028 * down, y: 1 - 0.045 * down)
            ctx?.translateBy(x: -bounds.midX, y: -bounds.midY)
        }
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)

        let bg: NSColor
        let fg: NSColor
        let border: NSColor

        switch style {
        case .primary:
            bg = MotionValue.color(Theme.porcelain, .white, hot)
            fg = Theme.obsidian
            border = Theme.porcelain
        case .danger:
            bg = Theme.dangerBg
            fg = Theme.dangerFg
            border = MotionValue.color(Theme.line, Theme.dangerFg.withAlphaComponent(0.45), hot)
        case .filterRow:
            bg = isActive ? .clear : MotionValue.color(.clear, Theme.modHi, hot)
            fg = isActive ? Theme.porcelain : MotionValue.color(Theme.muted, Theme.text, hot)
            border = .clear
        case .dock:
            bg = isActive ? Theme.porcelain : (MotionValue.color(.clear, Theme.modHi, hot))
            fg = isActive ? Theme.obsidian : (MotionValue.color(Theme.muted, Theme.text, hot))
            border = .clear
        case .ghost:
            bg = MotionValue.color(.clear, Theme.modHi, hot)
            fg = MotionValue.color(Theme.muted, Theme.porcelain, hot)
            border = .clear
        case .chip:
            bg = isActive ? Theme.porcelain : (MotionValue.color(Theme.mod2, Theme.modHi, hot))
            fg = isActive ? Theme.obsidian : Theme.muted
            border = isActive ? Theme.porcelain : (MotionValue.color(Theme.line, Theme.lineHi, hot))
        case .secondary:
            bg = isActive ? Theme.porcelain : (MotionValue.color(Theme.mod2, Theme.modHi, hot))
            fg = isActive ? Theme.obsidian : Theme.text
            border = isActive ? Theme.porcelain : (MotionValue.color(Theme.line, Theme.lineHi, hot))
        }

        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: cornerRadius, yRadius: cornerRadius)
        if bg != .clear {
            bg.setFill()
            path.fill()
        }
        if border != .clear {
            border.setStroke()
            path.lineWidth = 1.0
            path.stroke()
        }

        let weight: NSFont.Weight = (style == .primary || isActive) ? .semibold : .medium
        let font = Theme.uiFont(fontSize, weight: weight)
        if style == .filterRow {
            drawFilterLabel(font: font, color: fg)
            return
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
        let sz = (title as NSString).size(withAttributes: attrs)
        let pt = NSPoint(x: round((bounds.width - sz.width) * 0.5), y: round((bounds.height - sz.height) * 0.5))
        (title as NSString).draw(at: pt, withAttributes: attrs)
    }

    // Draw inside the button's existing hover and press transform. The glyph has no hit target.
    private func drawFilterLabel(font: NSFont, color: NSColor) {
        let accent = isActive ? Theme.filterAccent : Theme.muted
        let y = bounds.midY
        let icon = NSBezierPath()
        icon.lineJoinStyle = .round
        icon.lineCapStyle = .round
        icon.lineWidth = 1.35
        icon.move(to: NSPoint(x: 12, y: y + 2))
        icon.line(to: NSPoint(x: 20, y: y + 7))
        icon.line(to: NSPoint(x: 28, y: y + 2))
        icon.line(to: NSPoint(x: 20, y: y - 3))
        icon.close()
        icon.move(to: NSPoint(x: 12, y: y - 2))
        icon.line(to: NSPoint(x: 20, y: y - 7))
        icon.line(to: NSPoint(x: 28, y: y - 2))
        accent.setStroke()
        icon.stroke()

        let scope = trailingTitle as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.uiFont(10.5), .foregroundColor: accent.withAlphaComponent(0.90)]
        let size = scope.size(withAttributes: attrs)
        let right = bounds.maxX - ceil(size.width) - 4
        scope.draw(at: NSPoint(x: right, y: round(y - size.height / 2)), withAttributes: attrs)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let h = ceil((title as NSString).size(withAttributes: [.font: font]).height)
        let rect = NSRect(x: 39, y: round(y - h / 2), width: max(0, right - 44), height: h)
        (title as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}

// MARK: - SegmentedPillControl (Replicates RubberSegmentControl)

final class SegmentedPillControl: NSView {
    let items: [String]
    private let indicator = MotionValue()
    var selectedIndex: Int = 0 {
        didSet {
            guard selectedIndex != oldValue else { return }
            if items.indices.contains(oldValue) && items.indices.contains(selectedIndex) {
                indicator.move(from: CGFloat(oldValue), to: CGFloat(selectedIndex), in: self, duration: 0.20)
            }
            needsDisplay = true
        }
    }
    var isEnabled: Bool = true { didSet { needsDisplay = true } }
    var bgColor: NSColor = Theme.track
    var showBorder: Bool = true
    var controlHeight: CGFloat
    var fontSize: CGFloat
    var outerRadius: CGFloat
    var inset: CGFloat
    var onSelectionChanged: ((Int) -> Void)?

    private var hoveredIndex: Int = -1
    private var tracking: NSTrackingArea?

    init(items: [String], selected: Int = 0, height: CGFloat = 28, fontSize: CGFloat = 11.5, radius: CGFloat = 10, inset: CGFloat = 3) {
        self.items = items
        self.selectedIndex = selected
        self.controlHeight = height
        self.fontSize = fontSize
        self.outerRadius = radius
        self.inset = inset
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let font = Theme.uiFont(fontSize, weight: .semibold)
        let maxW = items.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 40
        return NSSize(width: CGFloat(items.count) * (ceil(maxW) + 18) + inset * 2, height: controlHeight)
    }

    func setSelectedIndex(_ index: Int, silent: Bool = true) {
        selectedIndex = index
        needsDisplay = true
        if !silent && index >= 0 && index < items.count {
            onSelectionChanged?(index)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    private func slotIndex(at pt: NSPoint) -> Int {
        guard !items.isEmpty else { return -1 }
        let innerW = bounds.width - inset * 2
        guard innerW > 0 else { return -1 }
        let idx = Int(floor((pt.x - inset) / (innerW / CGFloat(items.count))))
        return max(0, min(items.count - 1, idx))
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let idx = bounds.contains(pt) ? slotIndex(at: pt) : -1
        if idx != hoveredIndex { hoveredIndex = idx; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != -1 { hoveredIndex = -1; needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, !items.isEmpty else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let idx = slotIndex(at: pt)
        if idx >= 0 && idx < items.count {
            selectedIndex = idx
            needsDisplay = true
            onSelectionChanged?(idx)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1.0 : 0.40)
        let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: outerRadius, yRadius: outerRadius)
        if bgColor != .clear {
            bgColor.setFill()
            outer.fill()
        }
        if showBorder {
            Theme.line.setStroke()
            outer.lineWidth = 1.0
            outer.stroke()
        }

        guard !items.isEmpty else { return }
        let innerRect = bounds.insetBy(dx: inset, dy: inset)
        let slotW = innerRect.width / CGFloat(items.count)
        let pillR = max(4, outerRadius - inset)

        var activePath: NSBezierPath?
        if items.indices.contains(selectedIndex) {
            let pos = indicator.display(CGFloat(selectedIndex))
            let stretch = min(0.14, abs(pos - CGFloat(selectedIndex)) * 0.25)
            let width = slotW * (1 + stretch)
            let left = max(innerRect.minX, min(innerRect.maxX - width, innerRect.minX + (pos - stretch / 2) * slotW))
            let pillRect = NSRect(x: left, y: innerRect.minY, width: width, height: innerRect.height)
            activePath = NSBezierPath(roundedRect: pillRect, xRadius: pillR, yRadius: pillR)
        }

        if items.indices.contains(hoveredIndex) && hoveredIndex != selectedIndex && isEnabled {
            let slot = NSRect(x: innerRect.minX + CGFloat(hoveredIndex) * slotW, y: innerRect.minY, width: slotW, height: innerRect.height)
            Theme.modHi.withAlphaComponent(0.6).setFill()
            NSBezierPath(roundedRect: slot, xRadius: pillR, yRadius: pillR).fill()
        }
        Theme.porcelain.setFill()
        activePath?.fill()

        for i in 0..<items.count {
            let isSel = (i == selectedIndex)
            let slotRect = NSRect(x: innerRect.minX + CGFloat(i) * slotW, y: innerRect.minY, width: slotW, height: innerRect.height)
            let font = Theme.uiFont(fontSize, weight: isSel ? .semibold : .regular)
            let color = i == hoveredIndex ? Theme.porcelain : Theme.muted
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let sz = (items[i] as NSString).size(withAttributes: attrs)
            let pt = NSPoint(x: slotRect.minX + (slotRect.width - sz.width) * 0.5,
                             y: slotRect.minY + (slotRect.height - sz.height) * 0.5)
            // Clip the text colour to the moving pill, including intermediate slots.
            (items[i] as NSString).draw(at: pt, withAttributes: attrs)
            if let path = activePath, path.bounds.intersects(slotRect) {
                NSGraphicsContext.saveGraphicsState()
                path.addClip()
                (items[i] as NSString).draw(at: pt, withAttributes: [.font: font, .foregroundColor: Theme.obsidian])
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }
}

// MARK: - SquishToggle (Replicates SquishSwitchControl)

final class SquishToggle: NSView {
    private let slide = MotionValue()
    var isOn: Bool = false {
        didSet { slide.move(from: oldValue ? 1 : 0, to: isOn ? 1 : 0, in: self, duration: 0.18) }
    }
    var isEnabled: Bool = true { didSet { needsDisplay = true } }
    var onToggled: ((Bool) -> Void)?

    private let w: CGFloat
    private let h: CGFloat

    init(width: CGFloat = 38, height: CGFloat = 21, isOn: Bool = false) {
        self.w = width
        self.h = height
        self.isOn = isOn
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: w, height: h) }

    func setOn(_ on: Bool, notify: Bool = false) {
        if isOn != on {
            isOn = on
            needsDisplay = true
            if notify { onToggled?(on) }
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isOn.toggle()
        needsDisplay = true
        onToggled?(isOn)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1.0 : 0.36)
        let r = bounds.height * 0.5
        let trackPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
        let progress = slide.display(isOn ? 1 : 0)
        MotionValue.color(Theme.mod2, Theme.porcelain, progress).setFill()
        trackPath.fill()
        MotionValue.color(Theme.lineHi, Theme.porcelain, progress).setStroke()
        trackPath.lineWidth = 1.0
        trackPath.stroke()

        let pad: CGFloat = 2.5
        let knobD = bounds.height - pad * 2
        let extra = 0.22 * knobD * 4 * progress * (1 - progress)
        let knobX = pad + (bounds.width - 2 * pad - knobD - extra) * progress
        let knobRect = NSRect(x: knobX, y: pad, width: knobD + extra, height: knobD)
        let knob = NSBezierPath(roundedRect: knobRect, xRadius: knobD / 2, yRadius: knobD / 2)
        MotionValue.color(Theme.muted, Theme.obsidian, progress).setFill()
        knob.fill()
    }
}

// MARK: - DarkCapsuleSlider (Custom smooth slider track + porcelain fill + capsule thumb)

final class DarkCapsuleSlider: NSView {
    var minValue: Double
    var maxValue: Double
    var doubleValue: Double {
        didSet {
            doubleValue = max(minValue, min(maxValue, doubleValue))
            needsDisplay = true
        }
    }
    var step: Double = 1.0
    var isEnabled: Bool = true { didSet { needsDisplay = true } }

    var onDragStart: (() -> Void)?
    var onValueChanged: ((Double) -> Void)?
    var onDragEnd: (() -> Void)?
    var onDoubleClick: (() -> Void)?

    private let grip = MotionValue()
    private var dragging = false {
        didSet { grip.move(from: oldValue ? 1 : 0, to: dragging ? 1 : 0, in: self, duration: 0.12) }
    }
    private var fineDrag = false
    private var lastX: CGFloat = 0

    init(min: Double, max: Double, value: Double, step: Double = 1.0) {
        self.minValue = min
        self.maxValue = max
        self.doubleValue = value
        self.step = step
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 18) }

    private func snap(_ v: Double) -> Double {
        let clamped = max(minValue, min(maxValue, v))
        guard step > 0 else { return clamped }
        return (clamped / step).rounded() * step
    }

    private func valueForX(_ x: CGFloat) -> Double {
        let pad: CGFloat = 8
        let usable = max(1, bounds.width - pad * 2)
        let frac = max(0, min(1, Double((x - pad) / usable)))
        return snap(minValue + frac * (maxValue - minValue))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.clickCount == 2, let dbl = onDoubleClick {
            dbl()
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        dragging = true
        fineDrag = event.modifierFlags.contains(.shift)
        lastX = pt.x
        onDragStart?()
        if !fineDrag {
            let next = valueForX(pt.x)
            if next != doubleValue {
                doubleValue = next
                onValueChanged?(next)
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, dragging else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let next: Double
        if fineDrag || event.modifierFlags.contains(.shift) {
            let dx = Double(pt.x - lastX)
            let gain = step < 1 ? 0.01 : max(0.15, (maxValue - minValue) / 1400.0)
            next = snap(doubleValue + dx * gain)
        } else {
            next = valueForX(pt.x)
        }
        lastX = pt.x
        if next != doubleValue {
            doubleValue = next
            onValueChanged?(next)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        fineDrag = false
        onDragEnd?()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1.0 : 0.36)
        let pad: CGFloat = 8
        let trackH: CGFloat = 4
        let midY = bounds.height * 0.5
        let trackRect = NSRect(x: pad, y: midY - trackH * 0.5, width: max(2, bounds.width - pad * 2), height: trackH)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: 2, yRadius: 2)
        Theme.mod2.setFill()
        trackPath.fill()

        let span = max(1e-9, maxValue - minValue)
        let frac = CGFloat(max(0, min(1, (doubleValue - minValue) / span)))
        let fillW = trackRect.width * frac
        if fillW > 0.5 {
            let fillRect = NSRect(x: trackRect.minX, y: trackRect.minY, width: fillW, height: trackH)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 2, yRadius: 2)
            Theme.porcelain.setFill()
            fillPath.fill()
        }

        let pressure = grip.display(dragging ? 1 : 0)
        let thumbW: CGFloat = 13 + pressure * 3
        let thumbH: CGFloat = 10 + pressure
        let cx = trackRect.minX + fillW
        let thumbRect = NSRect(x: cx - thumbW * 0.5, y: midY - thumbH * 0.5, width: thumbW, height: thumbH)
        let thumbPath = NSBezierPath(roundedRect: thumbRect, xRadius: thumbH * 0.5, yRadius: thumbH * 0.5)
        Theme.porcelain.setFill()
        thumbPath.fill()
        Theme.obsidian.withAlphaComponent(0.35).setStroke()
        thumbPath.lineWidth = 0.75
        thumbPath.stroke()
    }
}

// MARK: - ValueSliderRow (Label + Scrubbable/Editable Monospace Pill + Capsule Slider)

final class ValueSliderRow: NSView, NSTextFieldDelegate {
    let titleLabel: NSTextField
    let slider: DarkCapsuleSlider
    private let pillView: DarkCardView
    private let valueLabel: NSTextField
    private var editField: NSTextField?

    let unit: String
    let precision: Int         // 1 = integer, 10 = 0.1, 100 = 0.01
    var customFormatter: ((Int) -> String)?
    var onIntChanged: ((Int) -> Void)?
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?

    private var scrubDragging = false
    private var scrubLastX: CGFloat = 0
    private var scrubAccum: Double = 0
    var suppressCallbacks = false

    var isEnabled: Bool {
        get { slider.isEnabled }
        set {
            slider.isEnabled = newValue
            pillView.alphaValue = newValue ? 1.0 : 0.42
            titleLabel.textColor = newValue ? Theme.muted : Theme.dim
        }
    }

    var intValue: Int {
        get { Int((slider.doubleValue * Double(precision)).rounded()) }
        set {
            slider.doubleValue = Double(newValue) / Double(precision)
            updateLabel()
        }
    }

    init(label: String, min: Double, max: Double, value: Double, unit: String, precision: Int = 1, tip: String? = nil) {
        self.unit = unit
        self.precision = precision
        self.titleLabel = makeLabel(label, size: 12, color: Theme.muted)
        self.slider = DarkCapsuleSlider(min: min, max: max, value: value, step: 1.0 / Double(precision))
        self.pillView = DarkCardView(bg: Theme.mod2, border: Theme.line, radius: 6)
        self.valueLabel = makeLabel("", size: 11, color: Theme.porcelain, mono: true)
        self.valueLabel.alignment = .center
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if let tip = tip {
            titleLabel.toolTip = tip
            slider.toolTip = tip
        }
        pillView.toolTip = "左右拖动调整，按 Shift 细调。双击输入数值，Enter 确认，Esc 取消。"

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        pillView.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        slider.translatesAutoresizingMaskIntoConstraints = false

        pillView.addSubview(valueLabel)
        addSubview(titleLabel)
        addSubview(pillView)
        addSubview(slider)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),

            pillView.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            pillView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pillView.widthAnchor.constraint(greaterThanOrEqualToConstant: 48),
            pillView.heightAnchor.constraint(equalToConstant: 20),

            valueLabel.leadingAnchor.constraint(equalTo: pillView.leadingAnchor, constant: 6),
            valueLabel.trailingAnchor.constraint(equalTo: pillView.trailingAnchor, constant: -6),
            valueLabel.centerYAnchor.constraint(equalTo: pillView.centerYAnchor),

            slider.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            slider.leadingAnchor.constraint(equalTo: leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: trailingAnchor),
            slider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])

        slider.onDragStart = { [weak self] in self?.onDragStart?() }
        slider.onDragEnd = { [weak self] in self?.onDragEnd?() }
        slider.onValueChanged = { [weak self] _ in
            guard let self = self else { return }
            self.updateLabel()
            if !self.suppressCallbacks { self.onIntChanged?(self.intValue) }
        }
        updateLabel()
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateLabel() {
        let iv = intValue
        if let fmt = customFormatter {
            valueLabel.stringValue = fmt(iv)
        } else if precision == 1 {
            valueLabel.stringValue = "\(iv)\(unit)"
        } else {
            let v = Double(iv) / Double(precision)
            let s = precision == 10 ? String(format: "%.1f", v) : String(format: "%.2f", v).replacingOccurrences(of: #"(\.[0-9]*?)0+$"#, with: "$1", options: .regularExpression).replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
            valueLabel.stringValue = "\(s)\(unit)"
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard isEnabled, pillView.frame.contains(pt), editField == nil else {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount >= 2 {
            beginInlineEdit()
            return
        }
        scrubDragging = true
        scrubLastX = pt.x
        scrubAccum = slider.doubleValue
        onDragStart?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard scrubDragging else { super.mouseDragged(with: event); return }
        let pt = convert(event.locationInWindow, from: nil)
        let dx = Double(pt.x - scrubLastX)
        scrubLastX = pt.x
        let shift = event.modifierFlags.contains(.shift)
        let baseGain = slider.step < 1 ? 0.10 : max(1.0, (slider.maxValue - slider.minValue) / 200.0)
        let gain = shift ? (slider.step < 1 ? 0.01 : 0.15) : baseGain
        scrubAccum = max(slider.minValue, min(slider.maxValue, scrubAccum + dx * gain))
        let snapped = (scrubAccum / slider.step).rounded() * slider.step
        if snapped != slider.doubleValue {
            slider.doubleValue = snapped
            updateLabel()
            if !suppressCallbacks { onIntChanged?(intValue) }
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard scrubDragging else { super.mouseUp(with: event); return }
        scrubDragging = false
        onDragEnd?()
    }

    private func beginInlineEdit() {
        let tf = NSTextField()
        tf.font = Theme.monoFont(11)
        tf.textColor = Theme.porcelain
        tf.backgroundColor = Theme.mod2
        tf.isBezeled = false
        tf.focusRingType = .none
        tf.alignment = .center
        let displayNum = Double(intValue) / Double(precision)
        tf.stringValue = precision == 1 ? "\(intValue)" : String(format: "%g", displayNum)
        tf.delegate = self
        tf.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.isHidden = true
        pillView.addSubview(tf)
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: pillView.leadingAnchor, constant: 3),
            tf.trailingAnchor.constraint(equalTo: pillView.trailingAnchor, constant: -3),
            tf.centerYAnchor.constraint(equalTo: pillView.centerYAnchor)
        ])
        editField = tf
        window?.makeFirstResponder(tf)
        tf.selectText(nil)
    }

    private func finishInlineEdit(commit: Bool) {
        guard let tf = editField else { return }
        if commit {
            let cleaned = tf.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "%％°×"))
                .replacingOccurrences(of: "，", with: ".")
                .replacingOccurrences(of: ",", with: ".")
            if let num = Double(cleaned), num.isFinite {
                let target = (num / slider.step).rounded() * slider.step
                if target >= slider.minValue && target <= slider.maxValue {
                    slider.doubleValue = target
                    updateLabel()
                    if !suppressCallbacks { onIntChanged?(intValue) }
                }
            }
        }
        tf.removeFromSuperview()
        editField = nil
        valueLabel.isHidden = false
        window?.makeFirstResponder(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            finishInlineEdit(commit: true)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            finishInlineEdit(commit: false)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        finishInlineEdit(commit: true)
    }
}

// MARK: - AccordionCard (Replicates SpringAccordionCard)

final class AccordionCard: DarkCardView {
    let titleLabel: NSTextField
    let summaryLabel: NSTextField
    let chevronLabel: NSTextField
    let bodyStack: NSStackView
    let headerArea: NSView
    var isExpanded: Bool {
        didSet {
            guard oldValue != isExpanded else { return }
            bodyStack.isHidden = !isExpanded
            if isExpanded { MotionValue.reveal(bodyStack) }
            chevronLabel.stringValue = isExpanded ? "⌄" : "›"
            onExpandedChanged?(isExpanded)
        }
    }
    var onExpandedChanged: ((Bool) -> Void)?

    init(title: String, expanded: Bool = true, showCountBadge: Bool = false) {
        self.titleLabel = makeLabel(title, size: 12.5, weight: .semibold, color: Theme.text)
        self.summaryLabel = makeLabel(showCountBadge ? "0" : "", size: 10.5, color: Theme.muted, mono: true)
        self.chevronLabel = makeLabel(expanded ? "⌄" : "›", size: 14, weight: .medium, color: Theme.muted)
        self.bodyStack = makeVStack(spacing: 6, alignment: .leading)
        self.headerArea = NSView()
        self.isExpanded = expanded
        super.init(bg: Theme.mod, border: Theme.line, radius: 16)
        translatesAutoresizingMaskIntoConstraints = false

        let root = makeVStack(spacing: 0, alignment: .leading)
        headerArea.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        chevronLabel.translatesAutoresizingMaskIntoConstraints = false

        headerArea.addSubview(titleLabel)
        headerArea.addSubview(summaryLabel)
        headerArea.addSubview(chevronLabel)
        NSLayoutConstraint.activate([
            headerArea.heightAnchor.constraint(equalToConstant: 24),
            titleLabel.leadingAnchor.constraint(equalTo: headerArea.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerArea.centerYAnchor),
            chevronLabel.trailingAnchor.constraint(equalTo: headerArea.trailingAnchor),
            chevronLabel.centerYAnchor.constraint(equalTo: headerArea.centerYAnchor),
            summaryLabel.trailingAnchor.constraint(equalTo: chevronLabel.leadingAnchor, constant: -8),
            summaryLabel.centerYAnchor.constraint(equalTo: headerArea.centerYAnchor)
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(toggleExpanded))
        headerArea.addGestureRecognizer(click)

        bodyStack.isHidden = !expanded
        bodyStack.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 0, right: 0)

        root.addArrangedSubview(headerArea)
        root.addArrangedSubview(bodyStack)
        addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            headerArea.widthAnchor.constraint(equalTo: root.widthAnchor),
            bodyStack.widthAnchor.constraint(equalTo: root.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func toggleExpanded() {
        isExpanded.toggle()
    }

    func setSummary(_ text: String) {
        summaryLabel.stringValue = text
    }

    func setCount(_ n: Int) {
        summaryLabel.stringValue = "\(n)"
    }
}

// MARK: - DarkDisclosureSection (Replicates Dark Expander)

final class DarkDisclosureSection: NSView {
    let headerLabel: NSTextField
    let arrowLabel: NSTextField
    let bodyStack: NSStackView
    var isExpanded: Bool {
        didSet {
            guard oldValue != isExpanded else { return }
            bodyStack.isHidden = !isExpanded
            if isExpanded { MotionValue.reveal(bodyStack) }
            arrowLabel.stringValue = isExpanded ? "▾" : "▸"
        }
    }

    init(title: String, expanded: Bool = false, fontSize: CGFloat = 11.5) {
        self.headerLabel = makeLabel(title, size: fontSize, weight: .medium, color: Theme.muted)
        self.arrowLabel = makeLabel(expanded ? "▾" : "▸", size: fontSize, color: Theme.muted)
        self.bodyStack = makeVStack(spacing: 6, alignment: .leading)
        self.isExpanded = expanded
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let root = makeVStack(spacing: 6, alignment: .leading)
        let hdr = makeHStack(spacing: 6, alignment: .centerY)
        hdr.addArrangedSubview(arrowLabel)
        hdr.addArrangedSubview(headerLabel)
        hdr.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggle)))
        bodyStack.isHidden = !expanded

        root.addArrangedSubview(hdr)
        root.addArrangedSubview(bodyStack)
        addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            bodyStack.widthAnchor.constraint(equalTo: root.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func toggle() {
        isExpanded.toggle()
    }
}

// MARK: - DarkProgressBar & StatusDot

final class DarkProgressBar: NSView {
    var doubleValue: Double = 0 { didSet { needsDisplay = true } } // 0..100
    var indeterminate: Bool = false { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 6) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.height * 0.5
        let bg = NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r)
        Theme.mod2.setFill()
        bg.fill()
        let frac = indeterminate ? 0.35 : CGFloat(max(0, min(1, doubleValue / 100.0)))
        if frac > 0.005 {
            let fgRect = NSRect(x: 0, y: 0, width: max(bounds.height, bounds.width * frac), height: bounds.height)
            let fg = NSBezierPath(roundedRect: fgRect, xRadius: r, yRadius: r)
            Theme.porcelain.setFill()
            fg.fill()
        }
    }
}

final class StatusIndicatorView: NSView {
    enum State { case done, running, failed }
    var state: State = .done { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 16, height: 16) }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 2)
        let color: NSColor
        switch state {
        case .done: color = Theme.mint
        case .running: color = Theme.porcelain
        case .failed: color = Theme.dangerFg
        }
        let ring = NSBezierPath(ovalIn: rect)
        color.withAlphaComponent(0.22).setFill()
        ring.fill()
        color.setStroke()
        ring.lineWidth = 1.5
        ring.stroke()

        if state == .done {
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: rect.minX + rect.width * 0.26, y: rect.minY + rect.height * 0.48))
            tick.line(to: NSPoint(x: rect.minX + rect.width * 0.45, y: rect.minY + rect.height * 0.30))
            tick.line(to: NSPoint(x: rect.minX + rect.width * 0.74, y: rect.minY + rect.height * 0.68))
            tick.lineWidth = 1.6
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            color.setStroke()
            tick.stroke()
        } else if state == .failed {
            let x = NSBezierPath()
            x.move(to: NSPoint(x: rect.minX + 3.5, y: rect.minY + 3.5))
            x.line(to: NSPoint(x: rect.maxX - 3.5, y: rect.maxY - 3.5))
            x.move(to: NSPoint(x: rect.maxX - 3.5, y: rect.minY + 3.5))
            x.line(to: NSPoint(x: rect.minX + 3.5, y: rect.maxY - 3.5))
            x.lineWidth = 1.5
            x.lineCapStyle = .round
            color.setStroke()
            x.stroke()
        }
    }
}

// MARK: - DarkCheckbox

final class DarkCheckbox: NSView {
    var title: String { didSet { needsDisplay = true; invalidateIntrinsicContentSize() } }
    var isChecked: Bool { didSet { needsDisplay = true } }
    var isEnabled: Bool = true { didSet { needsDisplay = true } }
    var onChanged: ((Bool) -> Void)?

    init(_ title: String, checked: Bool = false) {
        self.title = title
        self.isChecked = checked
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let font = Theme.uiFont(11.5, weight: .medium)
        let sz = (title as NSString).size(withAttributes: [.font: font])
        return NSSize(width: min(260, 22 + ceil(sz.width) + 4), height: 20)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isChecked.toggle()
        needsDisplay = true
        onChanged?(isChecked)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1.0 : 0.38)
        let box = NSRect(x: 0.5, y: round((bounds.height - 15) * 0.5), width: 15, height: 15)
        let bp = NSBezierPath(roundedRect: box, xRadius: 4.5, yRadius: 4.5)
        (isChecked ? Theme.porcelain : Theme.mod2).setFill()
        bp.fill()
        (isChecked ? Theme.porcelain : Theme.lineHi).setStroke()
        bp.lineWidth = 1.0
        bp.stroke()

        if isChecked {
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: box.minX + 3.2, y: box.minY + 7.5))
            tick.line(to: NSPoint(x: box.minX + 6.0, y: box.minY + 4.6))
            tick.line(to: NSPoint(x: box.minX + 11.4, y: box.minY + 10.6))
            tick.lineWidth = 1.9
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            Theme.obsidian.setStroke()
            tick.stroke()
        }

        let font = Theme.uiFont(11.5, weight: .medium)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.text, .paragraphStyle: para]
        let textRect = NSRect(x: 22, y: round((bounds.height - 15) * 0.5), width: max(10, bounds.width - 24), height: 16)
        (title as NSString).draw(in: textRect, withAttributes: attrs)
    }
}

func makeSwitchRow(title: String, tip: String? = nil, width: CGFloat = 38, height: CGFloat = 21, titleSize: CGFloat = 12, bold: Bool = false) -> (container: NSView, toggle: SquishToggle, label: NSTextField) {
    let row = NSView()
    row.translatesAutoresizingMaskIntoConstraints = false
    let lbl = makeLabel(title, size: titleSize, weight: bold ? .semibold : .regular, color: Theme.text)
    if let tip = tip { lbl.toolTip = tip }
    let toggle = SquishToggle(width: width, height: height)
    lbl.translatesAutoresizingMaskIntoConstraints = false
    toggle.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(lbl)
    row.addSubview(toggle)
    NSLayoutConstraint.activate([
        row.heightAnchor.constraint(equalToConstant: max(height + 4, 24)),
        lbl.leadingAnchor.constraint(equalTo: row.leadingAnchor),
        lbl.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        lbl.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -8),
        toggle.trailingAnchor.constraint(equalTo: row.trailingAnchor),
        toggle.centerYAnchor.constraint(equalTo: row.centerYAnchor)
    ])
    return (row, toggle, lbl)
}
