// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

// Custom split / ROI preview canvas for LabWindow
private final class LabSurfaceView: NSView {
    var beforeImage: CGImage? { didSet { needsDisplay = true } }
    var afterImage: CGImage? { didSet { needsDisplay = true } }
    var sourceWidth: Int = 1
    var sourceHeight: Int = 1
    var roi: IntRect = IntRect(x: 0, y: 0, width: 512, height: 512) { didSet { needsDisplay = true } }
    var overview: Bool = true { didSet { needsDisplay = true } }
    var detail: Bool = false { didSet { needsDisplay = true } }
    var split: Double = 0.46 { didSet { needsDisplay = true } }
    var holdOriginal: Bool = false { didSet { needsDisplay = true } }
    var isBusy: Bool = false

    var onSelectRoi: ((Int, Int, Bool) -> Void)? // (x, y, doubleClick)
    var onDropTiff: ((URL) -> Void)?

    private var draggingSplit = false
    private var lastImageRect: CGRect = .zero

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isBusy ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isBusy else { return false }
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if urls.count == 1 && isTiffPath(urls[0].path) {
            onDropTiff?(urls[0])
            return true
        }
        return false
    }

    private func computeImageRect() -> CGRect {
        guard let img = beforeImage, bounds.width > 4, bounds.height > 4 else { return .zero }
        let iw = CGFloat(img.width), ih = CGFloat(img.height)
        var scale = min(bounds.width / iw, bounds.height / ih)
        if detail {
            let backing = window?.backingScaleFactor ?? 1.0
            scale = min(scale, 1.0 / backing)
        }
        let w = iw * scale, h = ih * scale
        return CGRect(x: (bounds.width - w) * 0.5, y: (bounds.height - h) * 0.5, width: w, height: h)
    }

    override func mouseDown(with event: NSEvent) {
        guard !isBusy, beforeImage != nil else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let r = computeImageRect()
        guard r.width > 1 && r.height > 1 else { return }
        if overview {
            let fx = Double((pt.x - r.minX) / r.width)
            let fy = Double((pt.y - r.minY) / r.height)
            guard fx >= 0 && fx <= 1 && fy >= 0 && fy <= 1 else { return }
            onSelectRoi?(Int(fx * Double(sourceWidth)), Int(fy * Double(sourceHeight)), event.clickCount == 2)
        } else {
            draggingSplit = true
            split = uClamp(Double((pt.x - r.minX) / r.width), 0, 1)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard draggingSplit else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let r = computeImageRect()
        guard r.width > 1 else { return }
        split = uClamp(Double((pt.x - r.minX) / r.width), 0, 1)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        draggingSplit = false
    }

    private func drawFlipped(_ img: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.interpolationQuality = detail ? .none : .high
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: rect)
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        Theme.canvasBg.setFill()
        bounds.fill()
        guard let bImg = beforeImage else { return }
        let r = computeImageRect()
        lastImageRect = r

        drawFlipped(bImg, in: r, ctx: ctx)
        if overview {
            let sw = max(1.0, Double(sourceWidth)), sh = max(1.0, Double(sourceHeight))
            let sel = CGRect(
                x: r.minX + CGFloat(Double(roi.x) / sw) * r.width,
                y: r.minY + CGFloat(Double(roi.y) / sh) * r.height,
                width: CGFloat(Double(roi.width) / sw) * r.width,
                height: CGFloat(Double(roi.height) / sh) * r.height
            )
            Theme.mint.withAlphaComponent(0.11).setFill()
            sel.fill()
            Theme.mint.setStroke()
            let bp = NSBezierPath(rect: sel)
            bp.lineWidth = 1.5
            bp.stroke()
        } else {
            let splitX = r.minX + r.width * CGFloat(split)
            if !holdOriginal, let aImg = afterImage {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: splitX, y: r.minY, width: r.maxX - splitX, height: r.height))
                drawFlipped(aImg, in: r, ctx: ctx)
                ctx.restoreGState()
            }
            Theme.porcelain.setFill()
            NSRect(x: splitX - 0.75, y: r.minY, width: 1.5, height: r.height).fill()

            let handleRect = NSRect(x: splitX - 16, y: r.minY + r.height * 0.83 - 12, width: 32, height: 24)
            let hp = NSBezierPath(roundedRect: handleRect, xRadius: 12, yRadius: 12)
            Theme.porcelain.setFill()
            hp.fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: Theme.uiFont(12, weight: .bold), .foregroundColor: Theme.obsidian]
            let sz = ("‹ ›" as NSString).size(withAttributes: attrs)
            ("‹ ›" as NSString).draw(at: NSPoint(x: handleRect.midX - sz.width * 0.5, y: handleRect.midY - sz.height * 0.5 - 1), withAttributes: attrs)
        }
    }
}

final class LabWindowController: NSWindowController, NSWindowDelegate {
    private let psBridge: PhotoshopBridge
    private let hostSource: SourceInfo?
    private let hostJobDir: URL?
    private let initialInput: String?
    private let initialFromPs: Bool
    var onEnterEditor: ((URL, SourceInfo) -> Void)?

    private var job: URL?
    private var plane: String?
    private var source: SourceInfo?
    private var output: LabOutput?
    private var lastFull: LabOutput?
    private var psLinked: [String: Any]?
    private var transparent = false
    private var busy = false
    private var closing = false
    private var overview = true
    private var detail = false
    private var written = false
    private nonisolated let cancelFlag = AtomicFlag()
    private var roi = IntRect(x: 0, y: 0, width: 512, height: 512)
    private var mapImage: CGImage?

    // UI Controls
    private let surface = LabSurfaceView(frame: .zero)
    private let splashBox = makeVStack(spacing: 12, alignment: .centerX)
    private let fileLabel = makeLabel("选择有星原图", size: 12, color: Theme.muted)
    private let statusLabel = makeLabel("", size: 12, color: Theme.muted)
    private let hintLabel = makeWrappingLabel("", size: 11, color: Theme.muted)
    private let legendLabel = makeLabel("", size: 11, color: Theme.muted)
    private let computeLabel = makeWrappingLabel("", size: 11, color: Theme.muted)
    private let progressBar = DarkProgressBar()

    private var tabButtons: [String: DarkButton] = [:]
    private var btnLocate: DarkButton!
    private var btnFit: DarkButton!
    private var btnActual: DarkButton!
    private var btnPreview: DarkButton!
    private var btnRun: DarkButton!
    private var btnExport: DarkButton!
    private var btnWritePs: DarkButton!
    private var btnEdit: DarkButton!
    private var btnStop: DarkButton!
    private var btnRecall: DarkButton!
    private var btnOpenTiff: DarkButton!
    private var btnReadPs: DarkButton!
    private var btnCopyOrig: DarkButton?

    private var swConv: SquishToggle!
    private var swCorrect: SquishToggle!
    private var swAutoPsf: SquishToggle!
    private var swNoise: SquishToggle!
    private var swSeparate: SquishToggle!
    private var swScreen: SquishToggle!
    private var swExact: SquishToggle!
    private var swCpu: SquishToggle!

    private var slSS: ValueSliderRow!
    private var slASH: ValueSliderRow!
    private var slSN: ValueSliderRow!
    private var slNSD: ValueSliderRow!
    private var slDN: ValueSliderRow!
    private var slIter: ValueSliderRow!

    private var fixRow: NSView!
    private var focusControls: NSStackView!
    private var psfRow: NSView!
    private var noiseControls: NSStackView!
    private var blendRow: NSView!
    private var exactRow: NSView!
    private var cardOne: DarkCardView!
    private var cardTwo: DarkCardView!
    private var cardThree: DarkCardView!
    private var setupCard: DarkCardView!
    private var keyMonitor: Any?

    init(psBridge: PhotoshopBridge, hostSource: SourceInfo?, hostJobDir: URL?, inputPath: String?, fromPs: Bool) {
        self.psBridge = psBridge
        self.hostSource = hostSource
        self.hostJobDir = hostJobDir
        self.initialInput = inputPath
        self.initialFromPs = fromPs

        let screenRect = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = min(1220, screenRect.width - 40)
        let h = min(848, screenRect.height - 40)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "MingStarSoft Lab  ·  智能预处理"
        win.minSize = NSSize(width: 920, height: 610)
        win.backgroundColor = Theme.shell
        win.appearance = NSAppearance(named: .darkAqua)
        win.titlebarAppearsTransparent = true
        win.center()
        super.init(window: win)
        win.delegate = self
        buildUI()
        installKeyboardMonitor()
        setStatus("选择一张有星原图。可单独运行任一步骤，也可以按顺序串联。")
        refreshUI()

        if inputPath != nil || fromPs {
            DispatchQueue.main.async { [weak self] in
                self?.loadInput(filename: inputPath, fromPs: fromPs)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func installKeyboardMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self = self, event.window === self.window else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { // Esc
                    if self.busy { self.cancelWork() } else { self.window?.close() }
                    return nil
                }
                if event.keyCode == 49 && self.output != nil && !self.overview && !self.busy { // Space
                    self.surface.holdOriginal = true
                    return nil
                }
            } else if event.type == .keyUp && event.keyCode == 49 {
                self.surface.holdOriginal = false
                return nil
            }
            return event
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if busy {
            closing = true
            cancelWork()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        LabEngine.discard(job)
        job = nil
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.shell.cgColor

        let root = makeVStack(spacing: 10, alignment: .leading)
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12)
        ])

        // Top Bar
        let topCard = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 12)
        topCard.translatesAutoresizingMaskIntoConstraints = false
        let topBar = makeHStack(spacing: 8, alignment: .centerY)
        topBar.addArrangedSubview(makeBrandIconView(size: 26))
        topBar.addArrangedSubview(makeLabel("MingStarSoft  /  Lab", size: 15, weight: .semibold, color: Theme.porcelain))
        fileLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        topBar.addArrangedSubview(fileLabel)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        topBar.addArrangedSubview(spacer)

        if hostSource != nil && hostSource?.mode == "pair" {
            let copyBtn = DarkButton("取当前原图", style: .secondary) { [weak self] in
                self?.loadInput(filename: nil, fromPs: false)
            }
            copyBtn.toolTip = "使用当前双图工程里的原图副本，不重新解码或修改原工程。"
            btnCopyOrig = copyBtn
            topBar.addArrangedSubview(copyBtn)
        }
        btnOpenTiff = DarkButton("打开单张 TIFF", style: .secondary) { [weak self] in self?.pickFile() }
        btnReadPs = DarkButton("从 Photoshop 读取", style: .secondary) { [weak self] in self?.loadInput(filename: nil, fromPs: true) }
        topBar.addArrangedSubview(btnOpenTiff)
        topBar.addArrangedSubview(btnReadPs)

        topCard.addSubview(topBar)
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: topCard.topAnchor, constant: 9),
            topBar.bottomAnchor.constraint(equalTo: topCard.bottomAnchor, constant: -9),
            topBar.leadingAnchor.constraint(equalTo: topCard.leadingAnchor, constant: 10),
            topBar.trailingAnchor.constraint(equalTo: topCard.trailingAnchor, constant: -10),
            topCard.heightAnchor.constraint(equalToConstant: 48)
        ])

        // Middle Area (Left Canvas + Right Sidebar)
        let midRow = NSView()
        midRow.translatesAutoresizingMaskIntoConstraints = false

        let leftCol = makeVStack(spacing: 8, alignment: .leading)
        let stageCard = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 12)
        stageCard.translatesAutoresizingMaskIntoConstraints = false
        let stageRow = makeHStack(spacing: 6, alignment: .centerY)
        for key in LabEngine.planes {
            let btn = DarkButton(planeName(key), style: .dock, fontSize: 11.5) { [weak self] in
                self?.changeView(plane: key, zoom: self?.detail ?? false)
            }
            tabButtons[key] = btn
            stageRow.addArrangedSubview(btn)
        }
        let stageSpacer = NSView()
        stageSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stageRow.addArrangedSubview(stageSpacer)
        btnLocate = DarkButton("定位", style: .dock, fontSize: 11) { [weak self] in self?.showMap() }
        btnFit = DarkButton("适应", style: .dock, fontSize: 11) { [weak self] in self?.changeView(plane: self?.plane, zoom: false) }
        btnActual = DarkButton("原大", style: .dock, fontSize: 11) { [weak self] in self?.changeView(plane: self?.plane, zoom: true) }
        stageRow.addArrangedSubview(btnLocate)
        stageRow.addArrangedSubview(btnFit)
        stageRow.addArrangedSubview(btnActual)
        stageCard.addSubview(stageRow)
        NSLayoutConstraint.activate([
            stageRow.topAnchor.constraint(equalTo: stageCard.topAnchor, constant: 6),
            stageRow.bottomAnchor.constraint(equalTo: stageCard.bottomAnchor, constant: -6),
            stageRow.leadingAnchor.constraint(equalTo: stageCard.leadingAnchor, constant: 8),
            stageRow.trailingAnchor.constraint(equalTo: stageCard.trailingAnchor, constant: -8),
            stageCard.heightAnchor.constraint(equalToConstant: 40)
        ])

        let surfaceCard = DarkCardView(bg: Theme.canvasBg, border: Theme.line, radius: 12)
        surfaceCard.translatesAutoresizingMaskIntoConstraints = false
        surface.translatesAutoresizingMaskIntoConstraints = false
        surface.onSelectRoi = { [weak self] x, y, dbl in
            self?.setRoi(x: x, y: y)
            if dbl && (self?.btnPreview.isEnabled ?? false) { self?.runLab(full: false) }
        }
        surface.onDropTiff = { [weak self] url in self?.loadInput(filename: url.path, fromPs: false) }
        surfaceCard.addSubview(surface)

        // Splash inside surface
        splashBox.addArrangedSubview(makeBrandIconView(size: 50))
        splashBox.addArrangedSubview(makeLabel("从一张星空原图开始", size: 18, weight: .semibold, color: Theme.porcelain))
        splashBox.addArrangedSubview(makeLabel("先选取一块星空，预览反卷积和去星效果", size: 12, color: Theme.muted))
        let chooseBtn = DarkButton("选择 TIFF 原图", style: .primary) { [weak self] in self?.pickFile() }
        splashBox.addArrangedSubview(chooseBtn)
        surfaceCard.addSubview(splashBox)
        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: surfaceCard.topAnchor, constant: 4),
            surface.bottomAnchor.constraint(equalTo: surfaceCard.bottomAnchor, constant: -4),
            surface.leadingAnchor.constraint(equalTo: surfaceCard.leadingAnchor, constant: 4),
            surface.trailingAnchor.constraint(equalTo: surfaceCard.trailingAnchor, constant: -4),
            splashBox.centerXAnchor.constraint(equalTo: surfaceCard.centerXAnchor),
            splashBox.centerYAnchor.constraint(equalTo: surfaceCard.centerYAnchor)
        ])

        leftCol.addArrangedSubview(stageCard)
        leftCol.addArrangedSubview(surfaceCard)
        leftCol.addArrangedSubview(legendLabel)
        NSLayoutConstraint.activate([
            stageCard.widthAnchor.constraint(equalTo: leftCol.widthAnchor),
            surfaceCard.widthAnchor.constraint(equalTo: leftCol.widthAnchor),
            legendLabel.widthAnchor.constraint(equalTo: leftCol.widthAnchor)
        ])

        // Right Sidebar (308px)
        let rightCol = makeVStack(spacing: 10, alignment: .leading)
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        let toolsStack = makeVStack(spacing: 8, alignment: .leading)
        buildControls(in: toolsStack)
        docView.addSubview(toolsStack)
        scroll.documentView = docView
        NSLayoutConstraint.activate([
            toolsStack.topAnchor.constraint(equalTo: docView.topAnchor),
            toolsStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            toolsStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            toolsStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            docView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])

        // Bottom action buttons in right sidebar
        let actions = makeVStack(spacing: 7, alignment: .leading)
        btnPreview = DarkButton("预览局部", style: .secondary) { [weak self] in self?.runLab(full: false) }
        btnRun = DarkButton("处理全图", style: .primary) { [weak self] in self?.runLab(full: true) }
        btnExport = DarkButton("导出 16 位 TIFF", style: .secondary) { [weak self] in self?.pickExport() }
        btnWritePs = DarkButton("写回 Photoshop", style: .secondary) { [weak self] in self?.writeToPs() }
        btnEdit = DarkButton("进入精调   →", style: .primary) { [weak self] in self?.enterEditor() }
        btnEdit.translatesAutoresizingMaskIntoConstraints = false
        btnEdit.heightAnchor.constraint(equalToConstant: 35).isActive = true

        let pair1 = makeEqualRow(btnPreview, btnRun)
        let pair2 = makeEqualRow(btnExport, btnWritePs)
        actions.addArrangedSubview(pair1)
        actions.addArrangedSubview(pair2)
        actions.addArrangedSubview(btnEdit)
        actions.addArrangedSubview(hintLabel)
        NSLayoutConstraint.activate([
            pair1.widthAnchor.constraint(equalTo: actions.widthAnchor),
            pair2.widthAnchor.constraint(equalTo: actions.widthAnchor),
            btnEdit.widthAnchor.constraint(equalTo: actions.widthAnchor),
            hintLabel.widthAnchor.constraint(equalTo: actions.widthAnchor)
        ])

        rightCol.addArrangedSubview(scroll)
        rightCol.addArrangedSubview(actions)
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalTo: rightCol.widthAnchor),
            actions.widthAnchor.constraint(equalTo: rightCol.widthAnchor)
        ])

        midRow.addSubview(leftCol)
        midRow.addSubview(rightCol)
        NSLayoutConstraint.activate([
            leftCol.topAnchor.constraint(equalTo: midRow.topAnchor),
            leftCol.bottomAnchor.constraint(equalTo: midRow.bottomAnchor),
            leftCol.leadingAnchor.constraint(equalTo: midRow.leadingAnchor),
            rightCol.topAnchor.constraint(equalTo: midRow.topAnchor),
            rightCol.bottomAnchor.constraint(equalTo: midRow.bottomAnchor),
            rightCol.trailingAnchor.constraint(equalTo: midRow.trailingAnchor),
            rightCol.widthAnchor.constraint(equalToConstant: 308),
            leftCol.trailingAnchor.constraint(equalTo: rightCol.leadingAnchor, constant: -10)
        ])

        // Footer Status + Progress + Cancel
        let foot = makeHStack(spacing: 12, alignment: .centerY)
        let meter = makeVStack(spacing: 6, alignment: .leading)
        meter.addArrangedSubview(statusLabel)
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        meter.addArrangedSubview(progressBar)
        NSLayoutConstraint.activate([
            statusLabel.widthAnchor.constraint(equalTo: meter.widthAnchor),
            progressBar.widthAnchor.constraint(equalTo: meter.widthAnchor)
        ])
        btnStop = DarkButton("取消处理", style: .danger) { [weak self] in self?.cancelWork() }
        foot.addArrangedSubview(meter)
        foot.addArrangedSubview(btnStop)

        root.addArrangedSubview(topCard)
        root.addArrangedSubview(midRow)
        root.addArrangedSubview(foot)
        NSLayoutConstraint.activate([
            topCard.widthAnchor.constraint(equalTo: root.widthAnchor),
            midRow.widthAnchor.constraint(equalTo: root.widthAnchor),
            foot.widthAnchor.constraint(equalTo: root.widthAnchor)
        ])
    }

    private func makeEqualRow(_ a: NSView, _ b: NSView) -> NSView {
        let row = makeHStack(spacing: 8, alignment: .centerY)
        row.distribution = .fillEqually
        a.translatesAutoresizingMaskIntoConstraints = false
        b.translatesAutoresizingMaskIntoConstraints = false
        a.heightAnchor.constraint(equalToConstant: 32).isActive = true
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        row.addArrangedSubview(a)
        row.addArrangedSubview(b)
        return row
    }

    private func buildControls(in stack: NSStackView) {
        // Card 0: Lab AI Component One-Click Setup (shown when backend is not installed)
        setupCard = DarkCardView(bg: Theme.mod, border: Theme.mint, radius: 12)
        let setup = makeVStack(spacing: 8, alignment: .leading)
        let setupTitle = makeLabel("安装 Lab 离线 AI 组件", size: 13, weight: .semibold, color: Theme.porcelain)
        let setupDesc = makeWrappingLabel("单图反卷积、降噪与去星需下载约 387 MB 的官方 InDe 1.0.3 离线组件（提取跨平台 ONNX 模型与引擎，仅下载一次，之后完全离线运行）。", size: 11.5, color: Theme.muted)
        let dlBtn = DarkButton("自动下载并安装（387 MB）", style: .primary) { [weak self] in self?.installBackendOnline() }
        dlBtn.translatesAutoresizingMaskIntoConstraints = false
        dlBtn.heightAnchor.constraint(equalToConstant: 33).isActive = true
        let importBtn = DarkButton("导入本地 ZIP…", style: .secondary) { [weak self] in self?.pickBackendZip() }
        let pageBtn = DarkButton("官方下载页", style: .secondary) { [weak self] in self?.openBackendPage() }
        let subRow = makeEqualRow(importBtn, pageBtn)
        setup.addArrangedSubview(setupTitle)
        setup.addArrangedSubview(setupDesc)
        setup.addArrangedSubview(dlBtn)
        setup.addArrangedSubview(subRow)
        for v in [setupDesc, dlBtn, subRow] as [NSView] { v.widthAnchor.constraint(equalTo: setup.widthAnchor).isActive = true }
        embed(setup, in: setupCard, pad: 12)
        stack.addArrangedSubview(setupCard)

        // Card 1: 01 反卷积
        cardOne = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 12)
        let one = makeVStack(spacing: 6, alignment: .leading)
        let rConv = makeSwitchRow(title: "01  反卷积", width: 38, height: 21, titleSize: 13, bold: true)
        swConv = rConv.toggle; swConv.setOn(true)
        swConv.onToggled = { [weak self] _ in self?.refreshUI() }
        one.addArrangedSubview(rConv.container)

        let rCorrect = makeSwitchRow(title: "仅校正星形", width: 31, height: 18, titleSize: 11.5)
        fixRow = rCorrect.container; swCorrect = rCorrect.toggle
        swCorrect.onToggled = { [weak self] _ in self?.refreshUI() }
        one.addArrangedSubview(fixRow)

        focusControls = makeVStack(spacing: 6, alignment: .leading)
        slSS = ValueSliderRow(label: "星点锐化", min: 0, max: 0.70, value: 0.35, unit: "", precision: 100)
        slASH = ValueSliderRow(label: "星晕调整", min: -0.50, max: 0.50, value: 0.0, unit: "", precision: 100)
        slSN = ValueSliderRow(label: "非星锐化", min: 0, max: 1.00, value: 0.25, unit: "", precision: 100)
        let rAuto = makeSwitchRow(title: "自动估算非星 PSF", width: 31, height: 18, titleSize: 11.5)
        swAutoPsf = rAuto.toggle; swAutoPsf.setOn(true)
        swAutoPsf.onToggled = { [weak self] _ in self?.refreshUI() }
        slNSD = ValueSliderRow(label: "PSF 直径", min: 0, max: 8.0, value: 3.0, unit: "", precision: 10)
        psfRow = slNSD
        for sl in [slSS!, slASH!, slSN!, slNSD!] {
            sl.onIntChanged = { [weak self] _ in self?.refreshUI() }
        }
        focusControls.addArrangedSubview(slSS)
        focusControls.addArrangedSubview(slASH)
        focusControls.addArrangedSubview(slSN)
        focusControls.addArrangedSubview(rAuto.container)
        focusControls.addArrangedSubview(slNSD)
        one.addArrangedSubview(focusControls)
        embed(one, in: cardOne, pad: 12)
        stack.addArrangedSubview(cardOne)

        // Card 2: 02 降噪
        cardTwo = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 12)
        let two = makeVStack(spacing: 6, alignment: .leading)
        let rNoise = makeSwitchRow(title: "02  降噪", width: 38, height: 21, titleSize: 13, bold: true)
        swNoise = rNoise.toggle
        swNoise.onToggled = { [weak self] _ in self?.refreshUI() }
        two.addArrangedSubview(rNoise.container)

        noiseControls = makeVStack(spacing: 6, alignment: .leading)
        slDN = ValueSliderRow(label: "降噪强度", min: 0, max: 1.00, value: 0.50, unit: "", precision: 100)
        slIter = ValueSliderRow(label: "迭代次数", min: 1, max: 5, value: 1, unit: "", precision: 1)
        slDN.onIntChanged = { [weak self] _ in self?.refreshUI() }
        slIter.onIntChanged = { [weak self] _ in self?.refreshUI() }
        noiseControls.addArrangedSubview(slDN)
        noiseControls.addArrangedSubview(slIter)
        two.addArrangedSubview(noiseControls)
        embed(two, in: cardTwo, pad: 12)
        stack.addArrangedSubview(cardTwo)

        // Card 3: 03 去星与分层
        cardThree = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 12)
        let three = makeVStack(spacing: 6, alignment: .leading)
        let rSep = makeSwitchRow(title: "03  去星与分层", width: 38, height: 21, titleSize: 13, bold: true)
        swSeparate = rSep.toggle; swSeparate.setOn(true)
        swSeparate.onToggled = { [weak self] _ in self?.refreshUI() }
        three.addArrangedSubview(rSep.container)

        let rScreen = makeSwitchRow(title: "用滤色合成星点", tip: "关闭时采用线性减淡（添加）。按滤色流程合成时开启。", width: 31, height: 18, titleSize: 11.5)
        blendRow = rScreen.container; swScreen = rScreen.toggle
        swScreen.onToggled = { [weak self] _ in self?.refreshUI() }
        three.addArrangedSubview(blendRow)

        let rExact = makeSwitchRow(title: "精确重组", tip: "用分离前的 16 位数据减去星点。线性减淡能精确还原。", width: 31, height: 18, titleSize: 11.5)
        exactRow = rExact.container; swExact = rExact.toggle
        swExact.onToggled = { [weak self] _ in self?.applyExact() }
        three.addArrangedSubview(exactRow)
        embed(three, in: cardThree, pad: 12)
        stack.addArrangedSubview(cardThree)

        // Card 4: Device
        let devCard = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 12)
        let dev = makeVStack(spacing: 5, alignment: .leading)
        let rCpu = makeSwitchRow(title: "仅使用 CPU", width: 31, height: 18, titleSize: 11.5)
        swCpu = rCpu.toggle
        swCpu.onToggled = { [weak self] _ in self?.refreshUI() }
        dev.addArrangedSubview(rCpu.container)
        dev.addArrangedSubview(computeLabel)
        embed(dev, in: devCard, pad: 12)
        stack.addArrangedSubview(devCard)

        // Defaults / Recall
        let btnDefaults = DarkButton("恢复默认参数", style: .secondary) { [weak self] in self?.resetOptions() }
        btnRecall = DarkButton("返回上次全图", style: .secondary) { [weak self] in self?.recallFull() }
        let rowBtns = makeEqualRow(btnDefaults, btnRecall)
        stack.addArrangedSubview(rowBtns)

        for v in [setupCard!, cardOne!, cardTwo!, cardThree!, devCard, rowBtns] {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        for v in [rConv.container, fixRow!, focusControls!, slSS!, slASH!, slSN!, rAuto.container, slNSD!,
                  rNoise.container, noiseControls!, slDN!, slIter!, rSep.container, blendRow!, exactRow!, rCpu.container, computeLabel] {
            v.widthAnchor.constraint(equalTo: v.superview!.widthAnchor).isActive = true
        }
    }

    private func embed(_ inner: NSView, in card: NSView, pad: CGFloat) {
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: pad),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -pad),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: pad),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -pad)
        ])
    }

    private func planeName(_ key: String?) -> String {
        switch key {
        case "conv": return "反卷积"
        case "noise": return "降噪"
        case "bg": return "无星背景"
        case "in": return "星点"
        default: return "原图"
        }
    }

    private func captureOptions() -> LabOptions {
        LabOptions(
            device: swCpu.isOn ? "cpu" : "auto",
            conv: swConv.isOn,
            separate: swSeparate.isOn,
            noise: swNoise.isOn,
            unscreen: swScreen.isOn,
            ansp: swAutoPsf.isOn,
            correctOnly: swCorrect.isOn,
            ss: Double(slSS.intValue) / 100.0,
            ash: Double(slASH.intValue) / 100.0,
            sn: Double(slSN.intValue) / 100.0,
            nsd: Double(slNSD.intValue) / 10.0,
            dn: Double(slDN.intValue) / 100.0,
            iterations: slIter.intValue
        )
    }

    private func loadOptions(_ o: LabOptions, exact: Bool) {
        swConv.setOn(o.conv); swAutoPsf.setOn(o.ansp); swSeparate.setOn(o.separate)
        swNoise.setOn(o.noise); swScreen.setOn(o.unscreen); swCpu.setOn(o.device == "cpu")
        swCorrect.setOn(o.correctOnly); swExact.setOn(exact)
        slSS.intValue = Int(round(o.ss * 100)); slSN.intValue = Int(round(o.sn * 100))
        slASH.intValue = Int(round(o.ash * 100)); slDN.intValue = Int(round(o.dn * 100))
        slNSD.intValue = Int(round(o.nsd * 10)); slIter.intValue = o.iterations
        refreshUI()
    }

    private var exactWanted: Bool { !transparent && swExact.isOn && swSeparate.isOn && !swScreen.isOn }
    private func currentOptionsMatch() -> Bool { output?.options == captureOptions() }
    private func isCurrent() -> Bool { currentOptionsMatch() && output?.exact == exactWanted }

    private func refreshUI() {
        let o = captureOptions()
        let hasBackend = (LabEngine.tryBackend() != nil)
        let have = (source != nil)
        let same = isCurrent()
        let full = same && (output?.full == true)
        let ready = hasBackend && have && !busy && (o.conv || o.noise || o.separate)
        let fromPs = have && (source?.fromPhotoshop == true)
        setupCard?.isHidden = hasBackend

        btnOpenTiff.isEnabled = !busy
        btnReadPs.isEnabled = !busy
        btnCopyOrig?.isEnabled = !busy
        splashBox.isHidden = have
        surface.isHidden = !have
        surface.isBusy = busy
        btnStop.isHidden = !busy
        btnStop.isEnabled = busy && !cancelFlag.value
        progressBar.isHidden = !busy

        fixRow.isHidden = !o.conv
        focusControls.isHidden = !(o.conv && !o.correctOnly)
        psfRow.isHidden = o.ansp
        noiseControls.isHidden = !o.noise
        blendRow.isHidden = !o.separate
        exactRow.isHidden = !(o.separate && !o.unscreen && !transparent)
        swExact.isEnabled = !(written && output?.full == true) && !busy
        btnRecall.isEnabled = !busy && lastFull != nil && (!full || output !== lastFull || overview)

        cardOne.borderColor = o.conv ? Theme.lineHi : Theme.line
        cardTwo.borderColor = o.noise ? Theme.lineHi : Theme.line
        cardThree.borderColor = o.separate ? Theme.lineHi : Theme.line
        computeLabel.stringValue = o.device == "cpu"
            ? "使用 CPU 计算，可减少内存占用。"
            : "自动选择推理后端（macOS 默认使用高精度多核 CPU）。"

        btnPreview.isEnabled = ready
        btnPreview.title = full ? "查看选区" : "预览局部"
        btnRun.isEnabled = ready && !full
        btnExport.isEnabled = full && !busy && !transparent && source?.iccBytes != nil
        btnWritePs.isEnabled = full && fromPs && !busy && !written
        btnWritePs.title = (written && full) ? "已写回" : "写回 Photoshop"
        btnEdit.isEnabled = full && !busy && o.separate && !transparent
        btnEdit.title = (fromPs && psLinked == nil) ? "独立精调   →" : "进入精调   →"

        if !hasBackend { hintLabel.stringValue = "请先在上方点击「自动下载并安装」或「导入本地 ZIP」安装 Lab AI 组件。" }
        else if !o.conv && !o.noise && !o.separate { hintLabel.stringValue = "至少开启一个处理步骤。" }
        else if transparent { hintLabel.stringValue = "透明图层请写回 Photoshop 以保留透明度。精调请先用不透明盖印。" }
        else if output != nil && !same { hintLabel.stringValue = "参数已更改，画面保留上次结果。请重新处理。" }
        else if fromPs && psLinked == nil && o.separate { hintLabel.stringValue = "先写回再进入精调，可与 PS 图层联动。" }
        else if have && source?.iccBytes == nil { hintLabel.stringValue = "本机没有对应 ICC。预览仅供参考，建议写回原文档。" }
        else if !o.separate { hintLabel.stringValue = "可直接导出当前结果。开启去星后可进入精调。" }
        else if exactWanted { hintLabel.stringValue = "线性重组可还原分离前像素，底图会保留部分暗部噪声。" }
        else if full { hintLabel.stringValue = "选中上方图层可单独导出，也可将双层结果送入精调。" }
        else { hintLabel.stringValue = "局部用于快速试参，最终效果以全图处理为准。" }

        let activePlanes = (output?.options ?? o).outputs()
        for (k, b) in tabButtons {
            b.isHidden = !activePlanes.contains(k)
            b.isEnabled = !busy && output != nil
            b.isActive = (plane == k && !overview)
        }
        btnLocate.isEnabled = have && !busy
        btnFit.isEnabled = output != nil && !busy
        btnActual.isEnabled = output != nil && !busy
        btnLocate.isActive = overview && have
        btnFit.isActive = !overview && !detail && have
        btnActual.isActive = !overview && detail && have

        legendLabel.stringValue = !have
            ? "支持 8 / 16 位 RGB TIFF   ·   可拖入单张图像"
            : overview
                ? "点击图像定位   ·   \(roi.width) × \(roi.height) px   ·   X \(roi.x)   Y \(roi.y)"
                : "左侧原图   /   右侧\(planeName(plane))     ·     拖动分隔线对比   ·   按住空格看原图"
    }

    private func setStatus(_ msg: String, error: Bool = false) {
        statusLabel.stringValue = msg
        statusLabel.textColor = error ? Theme.dangerFg : Theme.muted
        statusLabel.toolTip = msg
    }

    private func cancelWork() {
        guard busy else { return }
        cancelFlag.value = true
        btnStop.isEnabled = false
        setStatus("正在停止当前任务…")
    }

    private func work(_ label: String, _ op: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        cancelFlag.value = false
        progressBar.doubleValue = 0
        setStatus(label)
        refreshUI()
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                try await op()
            } catch is CancellationError {
                self.setStatus("已取消，本次未完成的结果已丢弃。")
            } catch {
                self.setStatus(error.localizedDescription, error: true)
            }
            self.busy = false
            self.refreshUI()
            if self.closing { self.window?.close() }
        }
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.title = "选择有星原图"
        panel.allowedContentTypes = allowedTypes(["tif", "tiff"])
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            loadInput(filename: url.path, fromPs: false)
        }
    }

    private func installBackendOnline() {
        work("正在连接官方下载源…") { [weak self] in
            guard let self = self else { return }
            _ = try await LabEngine.downloadAndInstallBackend(
                isCancelled: { self.cancelFlag.value },
                progress: { p, msg in
                    DispatchQueue.main.async {
                        self.progressBar.doubleValue = p
                        self.setStatus(msg)
                    }
                }
            )
            self.setStatus("Lab AI 组件已自动安装完成，可直接预览局部或处理全图。")
        }
    }

    private func pickBackendZip() {
        let panel = NSOpenPanel()
        panel.title = "选择官方 InDe-1.0.3-local-windows-x64.zip"
        panel.allowedContentTypes = allowedTypes(["zip"])
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        work("正在校验并安装本地 Lab 组件…") { [weak self] in
            guard let self = self else { return }
            _ = try await Task.detached {
                try LabEngine.checkInstallEnvironment()
                return try LabEngine.installBackendFromZip(
                    zipURL: url, verifyOfficialSha256: true,
                    isCancelled: { self.cancelFlag.value },
                    progress: { p, msg in
                        DispatchQueue.main.async {
                            self.progressBar.doubleValue = p
                            self.setStatus(msg)
                        }
                    }
                )
            }.value
            self.setStatus("本地 Lab AI 组件安装完成，可直接预览局部或处理全图。")
        }
    }

    private func openBackendPage() {
        if let url = URL(string: LabEngine.backendReleasePage) {
            NSWorkspace.shared.open(url)
        }
    }

    func loadInput(filename: String?, fromPs: Bool) {
        work("正在读取单张原图…") { [weak self] in
            guard let self = self else { return }
            let dir = try AppPaths.newJobDirectory()
            var committed = false
            defer { if !committed { LabEngine.discard(dir) } }

            let next: SourceInfo
            var alpha = false
            if fromPs {
                let reply = try await self.psBridge.runAction(
                    jobDir: dir, action: "lab-read",
                    isCancelled: { self.cancelFlag.value },
                    onStatus: { self.setStatus($0) },
                    onProgress: { p in
                        self.progressBar.doubleValue = Double(p)
                        self.setStatus("读取 Photoshop 图层   \(p)%")
                    }
                )
                self.window?.makeKeyAndOrderFront(nil)
                next = try LabEngine.readPs(dir: dir, meta: reply)
                alpha = (reply["transparent"] as? NSNumber)?.boolValue ?? false
            } else if let filename = filename {
                next = try await Task.detached {
                    try TiffIO.readLab(filename: filename, dir: dir, isCancelled: { self.cancelFlag.value }) { p in
                        DispatchQueue.main.async {
                            self.progressBar.doubleValue = Double(p)
                            self.setStatus("读取 TIFF   \(p)%")
                        }
                    }
                }.value
            } else {
                guard let hs = self.hostSource, let hj = self.hostJobDir else {
                    throw StarSoftError("当前工程未保存独立的有星原图。")
                }
                next = try await Task.detached {
                    try LabEngine.copyOriginal(to: dir, from: hj, original: hs, isCancelled: { self.cancelFlag.value })
                }.value
            }

            let thumb = try await Task.detached {
                try LabEngine.preview(job: dir, dir: dir, plane: "lab-src", source: next,
                                      width: next.width, height: next.height,
                                      rect: IntRect(x: 0, y: 0, width: next.width, height: next.height),
                                      limit: 1280, isCancelled: { self.cancelFlag.value })
            }.value
            if self.cancelFlag.value { throw CancellationError() }

            let oldJob = self.job
            self.job = dir; committed = true
            self.source = next; self.mapImage = thumb; self.transparent = alpha
            self.output = nil; self.lastFull = nil; self.plane = nil; self.psLinked = nil; self.written = false
            self.surface.sourceWidth = next.width; self.surface.sourceHeight = next.height
            self.setRoi(x: next.width / 2, y: next.height / 2)
            let prefix = (filename == nil && !fromPs) ? "工程副本  ·  " : ""
            self.fileLabel.stringValue = "\(prefix)\(next.inputName)   ·   \(next.width) × \(next.height)   ·   \(next.depth) bit   ·   \(next.profile)"
            self.showMap()
            let desc = next.assumedSrgb ? "未嵌入 ICC，按 sRGB 处理。" : ""
            self.setStatus(desc + "点击星区定位，然后预览局部或直接处理全图。")
            LabEngine.discard(oldJob)
        }
    }

    private func setRoi(x: Int, y: Int) {
        guard let src = source else { return }
        let w = min(512, src.width), h = min(512, src.height)
        roi = IntRect(x: max(0, min(src.width - w, x - w / 2)), y: max(0, min(src.height - h, y - h / 2)), width: w, height: h)
        surface.roi = roi
        refreshUI()
    }

    private func showMap() {
        overview = true; detail = false
        surface.overview = true; surface.detail = false
        surface.beforeImage = mapImage; surface.afterImage = nil
        refreshUI()
    }

    private func display(plane name: String, zoom: Bool) async throws {
        guard let job = job, let src = source, let out = output else { return }
        let box = out.rect
        let region = (zoom && out.full) ? roi : box
        let whereRect = out.full ? region : IntRect(x: 0, y: 0, width: box.width, height: box.height)
        let origImg: CGImage
        if out.full && !zoom, let m = mapImage {
            origImg = m
        } else {
            origImg = try await Task.detached {
                try LabEngine.preview(job: job, dir: job, plane: "lab-src", source: src,
                                      width: src.width, height: src.height, rect: region, limit: 1280,
                                      isCancelled: { self.cancelFlag.value })
            }.value
        }
        let procImg = try await Task.detached {
            try LabEngine.preview(job: job, dir: out.planeFolder(for: name), plane: name, source: src,
                                  width: box.width, height: box.height, rect: whereRect, limit: 1280,
                                  isCancelled: { self.cancelFlag.value })
        }.value
        if cancelFlag.value { throw CancellationError() }
        surface.beforeImage = origImg
        surface.afterImage = procImg
        plane = name
        overview = false
        detail = zoom
        surface.overview = false
        surface.detail = zoom
        refreshUI()
        let modeLbl = out.full ? "全图" : "局部"
        let zoomLbl = zoom ? "选区 \(region.width) × \(region.height) px" : "适应窗口"
        let exactLbl = (out.exact && name == "bg") ? "  /  精确重组" : ""
        setStatus("\(modeLbl)   ·   \(out.device)   ·   \(String(format: "%.1f", out.seconds)) 秒   ·   \(zoomLbl)   ·   \(planeName(name))\(exactLbl)")
    }

    private func changeView(plane name: String?, zoom: Bool) {
        guard let name = name else { return }
        work("读取对比图…") { [weak self] in try await self?.display(plane: name, zoom: zoom) }
    }

    private func applyExact() {
        guard currentOptionsMatch(), let out = output, out.exact != exactWanted, !busy else { return }
        if out.full && written { swExact.setOn(out.exact); refreshUI(); return }
        work("准备线性重组底图…") { [weak self] in
            guard let self = self, let job = self.job, let src = self.source else { return }
            let prior = out.exact
            do {
                if self.exactWanted {
                    try await Task.detached { try LabEngine.matchBackground(job: job, source: src, result: out, isCancelled: { self.cancelFlag.value }) }.value
                }
                out.exact = self.exactWanted
                try await self.display(plane: "bg", zoom: self.detail)
            } catch {
                out.exact = prior
                self.swExact.setOn(prior)
                throw error
            }
        }
    }

    private func resetOptions() {
        loadOptions(LabOptions(), exact: false)
        if currentOptionsMatch(), let out = output, out.exact != exactWanted, !written { applyExact() }
    }

    private func recallFull() {
        guard let lf = lastFull else { return }
        work("读取已完成的全图…") { [weak self] in
            guard let self = self else { return }
            let prev = self.output
            self.loadOptions(lf.options, exact: lf.exact)
            self.output = lf
            let targetPlane = lf.options.separate ? "bg" : (lf.options.noise ? "noise" : "conv")
            do { try await self.display(plane: targetPlane, zoom: false) }
            catch { self.output = prev; throw error }
            if let prev = prev, prev !== lf { LabEngine.discard(prev.folder) }
        }
    }

    private func runLab(full: Bool) {
        if isCurrent() && output?.full == true { changeView(plane: plane, zoom: !full); return }
        if currentOptionsMatch(), let out = output, (full == out.full), (full || out.rect == roi), out.exact != exactWanted {
            applyExact(); return
        }
        if !full && isCurrent() && output?.rect == roi { changeView(plane: plane, zoom: true); return }

        let options = captureOptions()
        work("准备离线模型…") { [weak self] in
            guard let self = self, let job = self.job, let src = self.source else { return }
            let started = Date()
            let roiCopy = self.roi
            let next = try await Task.detached {
                try LabEngine.run(job: job, source: src, options: options, region: full ? nil : roiCopy,
                                  isCancelled: { self.cancelFlag.value }) { ev in
                    let stage = ev.stage == "stars" ? "去星" : (ev.stage == "noise" ? "降噪" : (ev.stage == "conv" ? "反卷积" : "准备输入"))
                    let dev = ev.device == "dml" ? "DirectML" : (ev.device == "coreml" ? "CoreML" : (ev.device == "cpu" ? "CPU" : (ev.device == "retry-cpu" ? "回退到 CPU" : "加载中")))
                    var line = ev.stage == "done" ? "正在生成对比图…" : "\(stage)   ·   \(dev)"
                    if ev.device == "retry-cpu" { line += "   ·   \(ev.message)" }
                    if ev.count > 0 { line += "   ·   \(ev.tile) / \(ev.count) 块   ·   \(Int(round(ev.fraction * 100)))%" }
                    let sec = Int(Date().timeIntervalSince(started))
                    line += String(format: "   ·   %02d:%02d", sec / 60, sec % 60)
                    let pct = ev.fraction * 100.0
                    let statusText = line
                    DispatchQueue.main.async {
                        self.progressBar.doubleValue = pct
                        self.setStatus(statusText)
                    }
                }
            }.value
            let prev = self.output
            self.output = next
            let selected = options.separate ? "bg" : (options.noise ? "noise" : "conv")
            do {
                if self.exactWanted {
                    try await Task.detached { try LabEngine.matchBackground(job: job, source: src, result: next, isCancelled: { self.cancelFlag.value }) }.value
                }
                next.exact = self.exactWanted
                try await self.display(plane: selected, zoom: !full)
            } catch {
                self.output = prev
                LabEngine.discard(next.folder)
                throw error
            }
            if let prev = prev, prev !== self.lastFull { LabEngine.discard(prev.folder) }
            if full {
                if let oldFull = self.lastFull { LabEngine.discard(oldFull.folder) }
                self.lastFull = next; self.psLinked = nil; self.written = false
            }
        }
    }

    private func pickExport() {
        guard let src = source, let p = plane else { return }
        let panel = NSSavePanel()
        panel.title = "导出 16 位 RGB TIFF"
        panel.allowedContentTypes = allowedTypes(["tif", "tiff"])
        panel.nameFieldStringValue = "\(src.docName)-\(planeName(p)).tif"
        if panel.runModal() == .OK, let url = panel.url {
            work("写入 16 位 TIFF…") { [weak self] in
                guard let self = self, let out = self.output else { return }
                try await Task.detached {
                    try TiffIO.exportLab(folder: out.planeFolder(for: p), plane: p, source: src, target: url, isCancelled: { self.cancelFlag.value })
                }.value
                self.setStatus("已导出   \(url.path)")
            }
        }
    }

    private func writeToPs() {
        guard let job = job, let out = output else { return }
        work("校验 Photoshop 原图…") { [weak self] in
            guard let self = self else { return }
            try LabEngine.saveJSON(["folder": out.folder.lastPathComponent, "exact": out.exact], in: job, name: "lab-apply.json")
            let reply = try await self.psBridge.runAction(
                jobDir: job, action: "lab-write",
                isCancelled: { self.cancelFlag.value },
                onStatus: { self.setStatus($0) },
                onProgress: { p in
                    self.progressBar.doubleValue = Double(p)
                    self.setStatus(p < 20 ? "校验源图层…" : "写入 Photoshop   \(p)%")
                }
            )
            self.window?.makeKeyAndOrderFront(nil)
            self.written = true
            if (reply["linked"] as? NSNumber)?.boolValue == true { self.psLinked = reply }
            self.setStatus(self.psLinked != nil
                ? "已写回独立图层。进入精调后仍可返回当前 Photoshop 文档。"
                : "已写回 Photoshop，可在原文档中一步撤销。")
        }
    }

    private func enterEditor() {
        guard let job = job, let src = source, let out = output else { return }
        work("准备精调数据…") { [weak self] in
            guard let self = self else { return }
            let linked = self.psLinked
            let (readyDir, info) = try await Task.detached {
                try LabEngine.prepare(job: job, source: src, output: out, psLinked: linked, isCancelled: { self.cancelFlag.value })
            }.value
            self.onEnterEditor?(readyDir, info)
            self.window?.close()
        }
    }
}
