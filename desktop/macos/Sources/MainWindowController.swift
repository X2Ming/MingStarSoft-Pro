// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

final class MainWindowController: NSWindowController, NSWindowDelegate {
    // Core services
    let ps = PhotoshopBridge()
    let worker = WorkerHost()
    var spec: ControlSpec!
    let params: RenderParams = { let p = RenderParams(); p.opticalKnee = true; return p }()

    // Session state
    var jobDir: URL?
    var source: SourceInfo?
    var preBoostVersion = 0
    var preSoftVersion = 0
    var displayFrame = 0
    var renderStep = 3
    var dragStage = 0
    var divisor = 1
    var softStage = false
    var brightStars: [NSPoint] = []
    var starIdx = -1

    var isRendering = false
    var renderQueued = false
    var isBusyIo = false
    nonisolated let ioCancelFlag = AtomicFlag()
    var ioCancelled: Bool {
        get { ioCancelFlag.value }
        set { ioCancelFlag.value = newValue }
    }
    var ready = false
    var initialLoad = false
    var closeAfterIo = false
    var revision = 0
    var historyIndex = -1
    var suppressSlider = false
    var applyingSnapshot = false
    var restoreFromEntry = false

    // Live preview / drag state
    var holdBefore = false
    var dragOwnerId: String? = nil
    var dragNeedsRender = false
    var awaitDragResult = false
    var liveInFlight = false
    var livePending = false
    var liveSoftEnabled = false
    var nativeShown = false
    var nativePending = false
    var softPreview = false
    var softToken = 0
    var savedZoom = 1.0, savedX = 0.0, savedY = 0.0
    var savedMode = 0

    // Mask preview / U Point state (used across MainWindow+UPointAndSheets.swift)
    var maskView = 0 // 0=result, 1=galaxy mask, 2=protect mask, 3=boost mask
    var resolvedMaskOpt: [Int]?
    var maskPresets: [[Int]]?
    var curveRegion = 0
    var scopeChoice: [Bool?] = [nil, nil, nil, nil]

    var uPointActiveId: String?
    var uPointAddKind: String?
    var subtractArmed = false
    var optionHeld = false
    var filterPanel: FilterPanel!
    var denyBytes = Data()
    var uPointShowOverlay = true
    var uPointSerial = 0
    var uPointCounts: [String: Int] = [:]
    var resumeMaskRender = false

    var zoneSolo = false
    var bwMask = false
    var bwAll = false
    var maskPending = false
    var maskEpoch = 0
    var maskTarget: String?
    var grayWidth = 0
    var grayHeight = 0
    var grayBytes = Data()

    var showStarHits = false
    var pickerData: Data?
    var smallPicker: Data?
    var pickerJobPath: String?
    var marks: [String: [Float]] = [:]
    var unmatchedIds: Set<String> = []

    // History state
    var historyEntries: [HistoryEntry] = []
    var redoBranch: [Int: Int] = [:]
    var presetScope = "both"

    // Timers & Monitors
    var debounceTimer: Timer?
    var keyMonitor: Any?
    var labController: LabWindowController?

    // UI References — Top Bar
    var btnFileMenu: DarkButton!
    var btnLabLaunch: DarkButton!
    var lblDocBadge: NSTextField!
    var btnCancelIo: DarkButton!
    var modeSeg: SegmentedPillControl!
    var btnUndo: DarkButton!
    var btnRedo: DarkButton!
    var btnWritePs: DarkButton!

    // UI References — Viewport & Floating Bars
    let viewport = ViewportView(frame: .zero)
    var emptyHintBox: NSStackView!
    var welcomeIconView: NSImageView!
    weak var introHostView: NSView?
    var startupIntro: StartupIntroView?
    var introTimer: Timer?
    var introKeyMonitor: Any?
    var introMouseMonitor: Any?
    var btnLabStart: DarkButton!
    var btnPhotoStart: DarkButton!
    var photoMode: Bool { source?.mode == "photo" }
    private var photoTitle: NSTextField!
    private var photoHelp: NSTextField!
    private var photoLooks: [DarkButton] = []
    var photoPane: NSStackView!
    private var starNavigation: NSStackView!
    private var btnFromQuick: DarkButton!
    var loadingOverlay: DarkCardView!
    var loadingMsgLabel: NSTextField!
    var loadingPctLabel: NSTextField!
    var loadingProgress: DarkProgressBar!
    var btnCancelLoad: DarkButton!

    var renderChip: DarkCardView!
    var renderChipLabel: NSTextField!
    var dragHintChip: DarkCardView!
    var dragHintLabel: NSTextField!
    var uPointReadoutChip: DarkCardView!
    var uPointReadoutLabel: NSTextField!

    var canvasAddBar: DarkCardView!
    var btnCanvasPoint: DarkButton!
    var btnCanvasLine: DarkButton!
    var canvasToolsBar: DarkCardView!
    var btnBwMask: DarkButton!
    var bwScopeSeg: SegmentedPillControl!
    var softToolsRow: NSStackView!
    var btnInspectNative: DarkButton!
    var swLiveSoft: SquishToggle!
    var nativePairCard: DarkCardView!
    var refSampleView: NSImageView!
    var resSampleView: NSImageView!

    // Floating bottom dock
    var viewModeSeg: SegmentedPillControl!
    var btnPrevStar: DarkButton!
    var btnNextStar: DarkButton!
    var lblStarNav: NSTextField!
    var lblZoom: NSTextField!

    // Right Inspector
    var inspectorScroll: NSScrollView!
    var quickPane: NSStackView!
    var manualPane: NSStackView!
    var quickPresetButtons: [DarkButton] = []
    var quickGradeSeg: SegmentedPillControl!
    var quickCoreSeg: SegmentedPillControl!
    var quickKnobsCard: AccordionCard!
    var slShrink: ValueSliderRow!, slBoost: ValueSliderRow!, slSoft: ValueSliderRow!
    var slCoreStrength: ValueSliderRow!, slCoreBlend: ValueSliderRow!, slMidResponse: ValueSliderRow!, slRange: ValueSliderRow!, slSat: ValueSliderRow!
    var swQuickGraded: SquishToggle!, swQuickRescue: SquishToggle!, swQuickFollow: SquishToggle!

    var stepSeg: SegmentedPillControl!
    var zoneViewSeg: SegmentedPillControl!
    var zoneScopeSeg: SegmentedPillControl!
    var scopeSeg: SegmentedPillControl!
    var stepPages: [NSStackView] = []
    var boostViewSeg: SegmentedPillControl!
    var legacyOptics: NSTextField!
    func legacyOpticsName(_ model: Int) -> String {
        model == 0 ? "旧版 · 经典柔焦" : "旧版 · PSF 星晕"
    }
    var gradeSeg: SegmentedPillControl!
    var step1Card: AccordionCard!, step2Card: AccordionCard!, step3Card: AccordionCard!
    var levelsAdvSection: DarkDisclosureSection!
    var curveModeNotice: NSTextField!
    var curveModesSeg: SegmentedPillControl!
    var curveRegionsSeg: SegmentedPillControl!
    var curvePlot: CurvePlotView!
    var curveReadingLabel: NSTextField!

    let rangeSummary = makeWrappingLabel("")
    var rangePanels: [Int: StarRangePanel] = [:]
    var knobs: [String: ValueSliderRow] = [:]
    var choices: [String: SegmentedPillControl] = [:]
    var checks: [String: SquishToggle] = [:]
    var sections: [String: NSView] = [:]
    var belongs: [String: Int] = [:]
    var buildingStep = 1

    // U Point Panel UI refs (built in extension)
    var uPointCard: AccordionCard!
    var btnAddPoint: DarkButton!, btnAddLine: DarkButton!, btnDupMask: DarkButton!, btnToggleOverlay: DarkButton!
    var uPointEmptyHint: NSTextField!
    var uPointListTray: DarkCardView!
    var uPointListStack: NSStackView!
    var uPointEditor: NSStackView!
    var zoneActionsStack: NSStackView!
    var zonePolaritySeg: SegmentedPillControl!
    var btnZoneReset: DarkButton!, btnZoneLink: DarkButton!, btnZoneSolo: DarkButton!
    var zoneHintLabel: NSTextField!
    var softActionsStack: NSStackView!
    var uPointPolaritySeg: SegmentedPillControl!
    var starActionsStack: NSStackView!
    var boostActionsStack: NSStackView!
    var boostChoiceSeg: SegmentedPillControl!
    var sourceChoiceSeg: SegmentedPillControl!
    var btnPinSample: DarkButton!, btnLinkPoint: DarkButton!
    var selectionHintLabel: NSTextField!
    var uPointPointSizeWrap: NSView!, uPointLineGapWrap: NSView!, uPointDfWrap: NSView!
    var starFineDisclosure: DarkDisclosureSection!
    var localMoreDisclosure: DarkDisclosureSection!
    var uPointEffectCard: DarkCardView!
    var uPointEffectTitle: NSTextField!
    var uPointGradeSeg: SegmentedPillControl!, uPointSmodeSeg: SegmentedPillControl!
    var uPointFilterGradesWrap: NSView!, uPointFilterCoreWrap: NSView!, uPointPsfWrap: NSView!, uPointFarWrap: NSView!
    var upSlSize: ValueSliderRow!, upSlGap: ValueSliderRow!, upSlOp: ValueSliderRow!
    var upSlLm: ValueSliderRow!, upSlChr: ValueSliderRow!, upSlDf: ValueSliderRow!
    var upSlAmt: ValueSliderRow!, upSlRange: ValueSliderRow!, upSlSwell: ValueSliderRow!
    var upSlCoreStr: ValueSliderRow!, upSlCoreBlend: ValueSliderRow!, upSlMidResp: ValueSliderRow!, upSlThr: ValueSliderRow!
    var upSlSat: ValueSliderRow!, upSlWarmth: ValueSliderRow!, upSlHue: ValueSliderRow!
    var upSlFar: ValueSliderRow!, upSlTint: ValueSliderRow!, upSlComp: ValueSliderRow!
    var upSwLock: SquishToggle!, upSwAdaptive: SquishToggle!, upSwRepair: SquishToggle!

    // History Drawer
    var historyCard: AccordionCard!
    var btnOpenProject: DarkButton!, btnSaveProject: DarkButton!
    var historyEmptyLabel: NSTextField!
    var historyListStack: NSStackView!
    var historyScroll: NSScrollView!

    // Bottom Status Bar
    var statusDot: StatusIndicatorView!
    var lblStatus: NSTextField!
    var lblCacheInfo: NSTextField!
    var chkUseGpu: DarkCheckbox!
    var progressBar: DarkProgressBar!
    var lblPercent: NSTextField!

    // Active sheet overlay
    var sheetBackdrop: NSView?

    // Computed helpers
    var zonePage: Bool { params.manual && params.step == 1 }
    var boostPage: Bool { params.manual && params.step == 2 }
    var zoneView: Bool { zonePage && maskView == 1 && viewport.viewMode == 0 }
    var maskIsVisible: Bool { bwMask || zoneView }

    var activeMasks: [LocalMask]? {
        get { zonePage ? params.zoneMasks : (boostPage ? params.boostMasks : params.localMasks) }
        set {
            if zonePage { params.zoneMasks = newValue }
            else if boostPage { params.boostMasks = newValue }
            else { params.localMasks = newValue }
        }
    }

    var canExport: Bool {
        ready && !liveInFlight && dragOwnerId == nil && !viewport.draggingUPoint && !isBusyIo && !isRendering && source != nil && viewport.afterImage != nil
    }

    var comparing: Bool {
        holdBefore || (!maskIsVisible && viewport.draggingPan)
    }

    var activeCompareStage: Int {
        if holdBefore { return 0 }
        if viewport.draggingUPoint { return zonePage ? 0 : (boostPage ? 1 : 2) }
        if viewport.draggingPan { return softStage ? 2 : ((renderStep == 2 && viewport.preBoostImage != nil) ? 1 : 0) }
        if dragOwnerId != nil || awaitDragResult { return dragStage }
        return 0
    }

    static let levelKeys = ["black", "white", "gamma", "smooth", "grad"]

    // MARK: - Init

    init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1400, height: 870),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "MingStarSoft Desktop · Lab 0.9.1 beta · U Point 4 · Photo R1.1"
        win.minSize = NSSize(width: 1080, height: 680)
        win.backgroundColor = Theme.shell
        win.appearance = NSAppearance(named: .darkAqua)
        win.titlebarAppearsTransparent = true
        win.center()
        super.init(window: win)
        win.delegate = self

        do {
            self.spec = try AppPaths.loadControlSpec()
        } catch {
            // Safe fallback spec if controls.json wasn't loaded yet
            self.spec = ControlSpec(controls: [
                "inCurveMode": [0, 2, 0], "outCurveMode": [0, 2, 0], "curveGraded": [0, 1, 0],
                "curveMagMain": [0, 200, 5], "curveMagBright": [0, 200, 30], "curveMagMiddle": [0, 200, 72], "curveMagFine": [0, 200, 100], "curveMagDust": [0, 200, 135],
                "graded": [0, 1, 0], "magMain": [0, 200, 5], "magBright": [0, 200, 30], "magMiddle": [0, 200, 72], "magFine": [0, 200, 100], "magDust": [0, 200, 135],
                "rescue": [0, 100, 0], "colorBlend": [0, 100, 65], "warmth": [-100, 100, 0], "hue": [-45, 45, 0],
                "inner": [0, 200, 50], "outer": [0, 200, 50], "sblend": [0, 3, 0], "sky": [0, 3, 0], "skyBase": [-1, 2, -1], "profile": [0, 3, 2], "balance": [0, 100, 65],
                "black": [0, 75, 20], "white": [15, 98, 60], "gamma": [40, 250, 122], "smooth": [0, 24, 4], "grad": [0, 100, 0],
                "opacity": [0, 100, 50], "coreStyle": [0, 1, 0], "layers": [1, 10, 3], "bmode": [0, 3, 0], "blackMask": [0, 1, 0],
                "limit": [0, 3000, 0], "grade": [0, 100, 78], "radius": [5, 80, 22], "strength": [1, 100, 100],
                "boostRange": [-1, 10000, -1], "boostCount": [-1, 2147483647, -1], "boostFine": [0, 1, 0], "boostFade": [0, 100, 15],
                "softRange": [-1, 10000, -1], "softCount": [-1, 2147483647, -1], "softFine": [0, 1, 0], "softFade": [0, 100, 15],
                "softGentle": [0, 1, 0], "softSmall": [0, 1, 0], "softRest": [0, 2, 0],
                "core": [0, 200, 0], "keep": [0, 100, 60], "cut": [15, 100, 28],
                "model": [0, 2, 2], "amount": [0, 1000, 240], "size": [55, 300, 112], "swell": [0, 200, 100],
                "coreStrength": [0, 200, 100], "coreBlend": [0, 100, 60], "midResponse": [0, 100, 45], "sat": [0, 200, 100],
                "follow": [0, 1, 0], "transition": [0, 100, 50], "threshold": [15, 100, 19], "far": [0, 100, 28], "tint": [0, 100, 85],
                "lock": [0, 1, 1], "adaptive": [0, 1, 1], "repair": [0, 1, 1], "smode": [0, 3, 0], "comp": [0, 200, 100]
            ], grades: [[120, 96, 75], [240, 112, 100], [360, 125, 118], [480, 140, 132]],
               coreStyles: ["tight": ["layers": 3, "core": 0, "keep": 0.6], "full": ["layers": 5, "core": 1.15, "keep": 0.55]])
        }

        worker.onProgress = { [weak self] pct, msg in
            guard let self = self else { return }
            let val = max(0, min(100, self.initialLoad ? 20 + 0.8 * Double(pct) : Double(pct)))
            self.setProgress(val, message: msg)
        }

        buildUI()
        installKeyboardMonitor()
        loadWorkspace()
        AppPaths.cleanupOldJobs()
    }

    required init?(coder: NSCoder) { fatalError() }

    func handleStartupArgs(_ args: [String]) {
        guard !args.isEmpty else {
            DispatchQueue.main.async { [weak self] in self?.startIntro(fromPhotoshop: false) }
            return
        }
        if (args.count == 1 && isTiffPath(args[0])) ||
            args[0].caseInsensitiveCompare("--lab") == .orderedSame ||
            args[0].caseInsensitiveCompare("--lab-ps") == .orderedSame {
            let img = isTiffPath(args[0]) ? args[0] : (args.count > 1 ? args[1] : nil)
            let fromPs = args[0].caseInsensitiveCompare("--lab-ps") == .orderedSame
            DispatchQueue.main.async { [weak self] in self?.showLab(inputPath: img, fromPs: fromPs) }
            return
        }
        if args.count == 1 && (args[0].lowercased().hasSuffix(".msf") || args[0].lowercased().hasSuffix(".starsoft")) && FileManager.default.fileExists(atPath: args[0]) {
            DispatchQueue.main.async { [weak self] in self?.beginOpenProject(url: URL(fileURLWithPath: args[0])) }
            return
        }
        if args.contains(where: { $0.caseInsensitiveCompare("--from-ps") == .orderedSame }) {
            DispatchQueue.main.async { [weak self] in
                self?.startIntro(fromPhotoshop: true)
                self?.beginReadFromPhotoshop()
            }
            return
        }
        for i in 0..<max(0, args.count - 2) {
            let isPair = args[i].caseInsensitiveCompare("--pair") == .orderedSame
            let isStars = args[i].caseInsensitiveCompare("--stars") == .orderedSame
            if isPair || isStars {
                let f1 = args[i + 1], f2 = args[i + 2]
                if FileManager.default.fileExists(atPath: f1) && FileManager.default.fileExists(atPath: f2) {
                    DispatchQueue.main.async { [weak self] in
                        self?.beginLoadTiffPair(firstPath: f1, bgPath: f2, firstIsStars: isStars, screenMode: false)
                    }
                }
                return
            }
        }
    }

    func handleOpenFiles(_ paths: [String]) {
        guard !isBusyIo && !isRendering, let first = paths.first else { return }
        if first.lowercased().hasSuffix(".msf") || first.lowercased().hasSuffix(".starsoft") {
            beginOpenProject(url: URL(fileURLWithPath: first))
        } else if isTiffPath(first) {
            if paths.count >= 2 && isTiffPath(paths[1]) {
                beginLoadTiffPair(firstPath: first, bgPath: paths[1], firstIsStars: false, screenMode: false)
            } else {
                showLab(inputPath: first, fromPs: false)
            }
        }
    }

    // MARK: - Window Lifecycle

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        stopIntro()
        if isBusyIo {
            closeAfterIo = true
            ioCancelled = true
            return false
        }
        saveWorkspace()
        shutdownSession()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        shutdownSession()
    }

    func windowDidResignKey(_ notification: Notification) {
        optionHeld = false; updateUPointReadout()
        holdBefore = false
        showStarHits = false
        if let owner = dragOwnerId { endAdjustment(owner) }
        if viewport.draggingUPoint { viewport.finishUPointDrag(commit: false) }
        viewport.finishPan()
        updateImageVisibility()
    }

    // MARK: - Build UI

    private func buildUI() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.shell.cgColor

        let root = makeVStack(spacing: 10, alignment: .leading)
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10)
        ])

        // MODULE A: Top Independent Rounded Bar (r=14, h=52)
        let topBar = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 14)
        topBar.translatesAutoresizingMaskIntoConstraints = false
        let topLeft = makeHStack(spacing: 8, alignment: .centerY)
        topLeft.addArrangedSubview(makeBrandIconView(size: 28))
        topLeft.addArrangedSubview(makeLabel("MingStarSoft", size: 14, weight: .bold, color: Theme.porcelain))
        topLeft.addArrangedSubview(makeLabel("0.9.1 U4 Photo R1.1", size: 10, color: Theme.dim, mono: true))

        let sep1 = NSView()
        sep1.wantsLayer = true; sep1.layer?.backgroundColor = Theme.line.cgColor
        sep1.translatesAutoresizingMaskIntoConstraints = false
        sep1.widthAnchor.constraint(equalToConstant: 1).isActive = true
        sep1.heightAnchor.constraint(equalToConstant: 18).isActive = true
        topLeft.addArrangedSubview(sep1)

        btnFileMenu = DarkButton("文件  ▾", style: .secondary, fontSize: 12) { [weak self] in self?.showFileMenu() }
        btnFileMenu.toolTip = "读取 Photoshop 文档、打开双 TIFF、管理 .msf 工程或导出 16 位成片。"
        topLeft.addArrangedSubview(btnFileMenu)

        btnLabLaunch = DarkButton("Lab", style: .secondary, fontSize: 12) { [weak self] in self?.showLab(inputPath: nil, fromPs: false) }
        btnLabLaunch.toolTip = "单张 TIFF 或 Photoshop 图层，反卷积、降噪与去星。"
        topLeft.addArrangedSubview(btnLabLaunch)

        lblDocBadge = makeLabel("未载入图像", size: 11, color: Theme.dim, mono: true)
        lblDocBadge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        topLeft.addArrangedSubview(lblDocBadge)

        btnCancelIo = DarkButton("取消", style: .danger, fontSize: 11.5) { [weak self] in self?.ioCancelled = true }
        btnCancelIo.isHidden = true
        topLeft.addArrangedSubview(btnCancelIo)

        modeSeg = SegmentedPillControl(items: ["快速调整", "分步精调"], selected: 0, height: 30, fontSize: 12.5, radius: 10, inset: 3)
        modeSeg.translatesAutoresizingMaskIntoConstraints = false
        modeSeg.widthAnchor.constraint(equalToConstant: 176).isActive = true
        modeSeg.onSelectionChanged = { [weak self] idx in self?.switchMode(manual: idx == 1) }

        let topRight = makeHStack(spacing: 6, alignment: .centerY)
        btnUndo = DarkButton("↶  撤销", style: .secondary, fontSize: 11.5) { [weak self] in self?.browseHistory(redo: false) }
        btnUndo.toolTip = "撤销上一次参数或选区调整 · ⌘Z"
        btnRedo = DarkButton("↷  重做", style: .secondary, fontSize: 11.5) { [weak self] in self?.browseHistory(redo: true) }
        btnRedo.toolTip = "沿当前历史分支重做 · ⇧⌘Z"
        btnWritePs = DarkButton("分层返回 PS  ↗", style: .primary, fontSize: 12.5) { [weak self] in
            self?.sendToPhotoshop()
        }
        btnWritePs.horizontalPad = 15
        btnWritePs.verticalPad = 8
        btnWritePs.toolTip = "初次返回时新建结果组。再次返回可只更新柔焦或保色层，支持一步撤销。"
        topRight.addArrangedSubview(btnUndo)
        topRight.addArrangedSubview(btnRedo)
        topRight.addArrangedSubview(btnWritePs)

        topBar.addSubview(topLeft)
        topBar.addSubview(modeSeg)
        photoTitle = makeLabel("通用柔焦", size: 13, weight: .semibold)
        photoTitle.translatesAutoresizingMaskIntoConstraints = false
        photoTitle.isHidden = true
        topBar.addSubview(photoTitle)
        photoTitle.centerXAnchor.constraint(equalTo: modeSeg.centerXAnchor).isActive = true
        photoTitle.centerYAnchor.constraint(equalTo: modeSeg.centerYAnchor).isActive = true
        topBar.addSubview(topRight)
        NSLayoutConstraint.activate([
            topBar.heightAnchor.constraint(equalToConstant: 52),
            topLeft.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            topLeft.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            topLeft.trailingAnchor.constraint(lessThanOrEqualTo: modeSeg.leadingAnchor, constant: -10),
            modeSeg.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            modeSeg.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            topRight.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -8),
            topRight.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            topRight.leadingAnchor.constraint(greaterThanOrEqualTo: modeSeg.trailingAnchor, constant: 10)
        ])

        // MODULE B + C: Main Workspace Row (Canvas + 10px gutter + Right 344px Inspector Stack)
        let mainRow = NSView()
        mainRow.translatesAutoresizingMaskIntoConstraints = false

        let canvasCard = DarkCardView(bg: Theme.canvasBg, border: Theme.line, radius: 16)
        canvasCard.translatesAutoresizingMaskIntoConstraints = false
        canvasCard.layer?.cornerRadius = 16
        canvasCard.layer?.masksToBounds = true
        viewport.translatesAutoresizingMaskIntoConstraints = false
        canvasCard.addSubview(viewport)
        NSLayoutConstraint.activate([
            viewport.topAnchor.constraint(equalTo: canvasCard.topAnchor, constant: 1),
            viewport.bottomAnchor.constraint(equalTo: canvasCard.bottomAnchor, constant: -1),
            viewport.leadingAnchor.constraint(equalTo: canvasCard.leadingAnchor, constant: 1),
            viewport.trailingAnchor.constraint(equalTo: canvasCard.trailingAnchor, constant: -1)
        ])
        wireViewportCallbacks()
        buildViewportOverlays(in: canvasCard)

        // Right Column: Scrollable Inspector + Pinned Bottom History Accordion
        let rightCol = makeVStack(spacing: 10, alignment: .leading)
        inspectorScroll = NSScrollView()
        inspectorScroll.translatesAutoresizingMaskIntoConstraints = false
        inspectorScroll.drawsBackground = false
        inspectorScroll.hasVerticalScroller = true
        inspectorScroll.autohidesScrollers = true
        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        let rightStack = makeVStack(spacing: 0, alignment: .leading)
        buildQuickPane(in: rightStack)
        buildManualPane(in: rightStack)
        docView.addSubview(rightStack)
        inspectorScroll.documentView = docView
        NSLayoutConstraint.activate([
            rightStack.topAnchor.constraint(equalTo: docView.topAnchor),
            rightStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            rightStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            rightStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            docView.widthAnchor.constraint(equalTo: inspectorScroll.contentView.widthAnchor)
        ])

        buildHistoryDrawer()
        rightCol.addArrangedSubview(inspectorScroll)
        rightCol.addArrangedSubview(historyCard)
        NSLayoutConstraint.activate([
            inspectorScroll.widthAnchor.constraint(equalTo: rightCol.widthAnchor),
            historyCard.widthAnchor.constraint(equalTo: rightCol.widthAnchor)
        ])

        mainRow.addSubview(canvasCard)
        mainRow.addSubview(rightCol)
        NSLayoutConstraint.activate([
            canvasCard.topAnchor.constraint(equalTo: mainRow.topAnchor),
            canvasCard.bottomAnchor.constraint(equalTo: mainRow.bottomAnchor),
            canvasCard.leadingAnchor.constraint(equalTo: mainRow.leadingAnchor),
            rightCol.topAnchor.constraint(equalTo: mainRow.topAnchor),
            rightCol.bottomAnchor.constraint(equalTo: mainRow.bottomAnchor),
            rightCol.trailingAnchor.constraint(equalTo: mainRow.trailingAnchor),
            rightCol.widthAnchor.constraint(equalToConstant: 344),
            canvasCard.trailingAnchor.constraint(equalTo: rightCol.leadingAnchor, constant: -10)
        ])

        // Loading modal card centered over workspace
        buildLoadingOverlay(in: mainRow)

        // MODULE D: Bottom Independent Rounded Status Bar
        let statusCard = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 11)
        statusCard.translatesAutoresizingMaskIntoConstraints = false
        let footerStack = makeVStack(spacing: 6, alignment: .leading)
        let stRow = makeHStack(spacing: 10, alignment: .centerY)
        statusDot = StatusIndicatorView()
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        lblStatus = makeLabel("就绪 · 点击左上「文件 ▾」读取 Photoshop 或双 TIFF", size: 12, weight: .medium, color: Theme.text)
        lblStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stSpacer = NSView()
        stSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        lblCacheInfo = makeLabel("", size: 11, color: Theme.dim, mono: true)
        chkUseGpu = DarkCheckbox("使用原生多核加速", checked: true)
        chkUseGpu.toolTip = "使用 macOS 原生多核 FP64 加速缩星、星核强化、柔焦镜绘制与合成。关闭则使用纯 JS CPU。"
        chkUseGpu.onChanged = { [weak self] _ in
            self?.setDeviceStatus("", "")
            self?.parametersChanged()
        }
        stRow.addArrangedSubview(statusDot)
        stRow.addArrangedSubview(lblStatus)
        stRow.addArrangedSubview(stSpacer)
        stRow.addArrangedSubview(lblCacheInfo)
        stRow.addArrangedSubview(chkUseGpu)

        let progRow = makeHStack(spacing: 10, alignment: .centerY)
        progressBar = DarkProgressBar()
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        lblPercent = makeLabel("0%", size: 11, weight: .semibold, color: Theme.muted, mono: true)
        lblPercent.alignment = .right
        lblPercent.translatesAutoresizingMaskIntoConstraints = false
        lblPercent.widthAnchor.constraint(equalToConstant: 40).isActive = true
        progRow.addArrangedSubview(progressBar)
        progRow.addArrangedSubview(lblPercent)

        footerStack.addArrangedSubview(stRow)
        footerStack.addArrangedSubview(progRow)
        statusCard.addSubview(footerStack)
        NSLayoutConstraint.activate([
            footerStack.topAnchor.constraint(equalTo: statusCard.topAnchor, constant: 7),
            footerStack.bottomAnchor.constraint(equalTo: statusCard.bottomAnchor, constant: -8),
            footerStack.leadingAnchor.constraint(equalTo: statusCard.leadingAnchor, constant: 14),
            footerStack.trailingAnchor.constraint(equalTo: statusCard.trailingAnchor, constant: -14),
            stRow.widthAnchor.constraint(equalTo: footerStack.widthAnchor),
            progRow.widthAnchor.constraint(equalTo: footerStack.widthAnchor)
        ])

        root.addArrangedSubview(topBar)
        root.addArrangedSubview(mainRow)
        root.addArrangedSubview(statusCard)
        NSLayoutConstraint.activate([
            topBar.widthAnchor.constraint(equalTo: root.widthAnchor),
            mainRow.widthAnchor.constraint(equalTo: root.widthAnchor),
            statusCard.widthAnchor.constraint(equalTo: root.widthAnchor)
        ])

        refreshControls()
        updateQuickUiVisuals()
        updateActionButtons()
    }

    private func buildViewportOverlays(in container: NSView) {
        introHostView = container
        // Empty state splash
        emptyHintBox = makeVStack(spacing: 10, alignment: .centerX)
        welcomeIconView = makeBrandIconView(size: 54)
        emptyHintBox.addArrangedSubview(welcomeIconView)
        emptyHintBox.addArrangedSubview(makeLabel("MingStarSoft Desktop · Lab 0.9.1", size: 15, weight: .semibold, color: Theme.porcelain))
        let hint = makeWrappingLabel("打开单张照片，或在「文件」中读取 Photoshop、双 TIFF 和 .msf / .starsoft 工程\n滚轮缩放 · 按住画布查看处理前并拖动平移 · 松开查看效果 · 支持拖入文件", size: 12, color: Theme.dim)
        hint.alignment = .center
        emptyHintBox.addArrangedSubview(hint)
        btnLabStart = DarkButton("单张原图   ·   打开 Lab", style: .secondary, fontSize: 12) { [weak self] in
            self?.showLab(inputPath: nil, fromPs: false)
        }
        btnPhotoStart = DarkButton("单张照片   ·   通用柔焦", style: .primary, fontSize: 12) { [weak self] in self?.openPhoto() }
        let startRow = makeHStack(spacing: 10)
        startRow.addArrangedSubview(btnLabStart)
        startRow.addArrangedSubview(btnPhotoStart)
        emptyHintBox.addArrangedSubview(startRow)
        container.addSubview(emptyHintBox)
        NSLayoutConstraint.activate([
            emptyHintBox.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            emptyHintBox.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])

        // Top-left U Point add bar
        canvasAddBar = DarkCardView(bg: Theme.overlay, border: Theme.line, radius: 10)
        canvasAddBar.translatesAutoresizingMaskIntoConstraints = false
        canvasAddBar.isHidden = true
        let addRow = makeHStack(spacing: 4, alignment: .centerY)
        btnCanvasPoint = DarkButton("＋  控制点", style: .dock, fontSize: 11.5) { [weak self] in self?.toggleUPointAddMode("point") }
        btnCanvasLine = DarkButton("＋  控制线", style: .dock, fontSize: 11.5) { [weak self] in self?.toggleUPointAddMode("line") }
        addRow.addArrangedSubview(btnCanvasPoint)
        addRow.addArrangedSubview(btnCanvasLine)
        canvasAddBar.addSubview(addRow)
        NSLayoutConstraint.activate([
            addRow.topAnchor.constraint(equalTo: canvasAddBar.topAnchor, constant: 4),
            addRow.bottomAnchor.constraint(equalTo: canvasAddBar.bottomAnchor, constant: -4),
            addRow.leadingAnchor.constraint(equalTo: canvasAddBar.leadingAnchor, constant: 4),
            addRow.trailingAnchor.constraint(equalTo: canvasAddBar.trailingAnchor, constant: -4)
        ])
        container.addSubview(canvasAddBar)

        // Top-right Mask / Native Inspect / Live Soft bar
        canvasToolsBar = DarkCardView(bg: Theme.overlay, border: Theme.line, radius: 10)
        canvasToolsBar.translatesAutoresizingMaskIntoConstraints = false
        canvasToolsBar.isHidden = true
        let toolsRow = makeHStack(spacing: 6, alignment: .centerY)
        btnBwMask = DarkButton("◐  黑白蒙版", style: .dock, fontSize: 11.5) { [weak self] in self?.toggleBwMask() }
        btnBwMask.toolTip = "暗灰表示几何范围，白色表示实际命中强度。按住 M 查看精确百分比。"
        bwScopeSeg = SegmentedPillControl(items: ["当前点", "全部合成"], selected: 0, height: 24, fontSize: 11, radius: 8, inset: 2)
        bwScopeSeg.translatesAutoresizingMaskIntoConstraints = false
        bwScopeSeg.widthAnchor.constraint(equalToConstant: 136).isActive = true
        bwScopeSeg.isHidden = true
        bwScopeSeg.onSelectionChanged = { [weak self] idx in
            guard let self else { return }
            self.bwAll = (idx == 1)
            if self.zonePage { self.requestLiveMask() } else { self.paintStarMask() }
        }

        softToolsRow = makeHStack(spacing: 6, alignment: .centerY)
        btnInspectNative = DarkButton("原像素核查", style: .dock, fontSize: 11.5) { [weak self] in self?.inspectNative() }
        btnInspectNative.toolTip = "以当前控制点或视口中心为准，重算原像素并对比全局与局部。再次点击或按 Esc 返回。"
        let liveLbl = makeLabel("局部优先", size: 11.5, color: Theme.muted)
        swLiveSoft = SquishToggle(width: 34, height: 19)
        swLiveSoft.toolTip = "拖动时自动预览。开启后优先刷新控制点附近，关闭时覆盖整个可见画面。"
        swLiveSoft.onToggled = { [weak self] on in
            self?.liveSoftEnabled = on
            if !on { self?.endSoftPreview() }
        }
        softToolsRow.addArrangedSubview(btnInspectNative)
        softToolsRow.addArrangedSubview(liveLbl)
        softToolsRow.addArrangedSubview(swLiveSoft)

        toolsRow.addArrangedSubview(btnBwMask)
        toolsRow.addArrangedSubview(bwScopeSeg)
        toolsRow.addArrangedSubview(softToolsRow)
        canvasToolsBar.addSubview(toolsRow)
        NSLayoutConstraint.activate([
            toolsRow.topAnchor.constraint(equalTo: canvasToolsBar.topAnchor, constant: 4),
            toolsRow.bottomAnchor.constraint(equalTo: canvasToolsBar.bottomAnchor, constant: -4),
            toolsRow.leadingAnchor.constraint(equalTo: canvasToolsBar.leadingAnchor, constant: 5),
            toolsRow.trailingAnchor.constraint(equalTo: canvasToolsBar.trailingAnchor, constant: -6)
        ])
        container.addSubview(canvasToolsBar)

        // Status chips (top center)
        (renderChip, renderChipLabel) = makeFloatingChip("正在更新预览…")
        (dragHintChip, dragHintLabel) = makeFloatingChip("原图  ·  松开查看效果")
        (uPointReadoutChip, uPointReadoutLabel) = makeFloatingChip("")
        container.addSubview(renderChip)
        container.addSubview(dragHintChip)
        container.addSubview(uPointReadoutChip)

        // Native 1:1 Global vs Local comparison card (bottom right)
        nativePairCard = DarkCardView(bg: Theme.overlay, border: Theme.lineHi, radius: 10)
        nativePairCard.translatesAutoresizingMaskIntoConstraints = false
        nativePairCard.isHidden = true
        let sampleRow = makeHStack(spacing: 8, alignment: .centerY)
        (refSampleView, _) = addSampleSlot(to: sampleRow, title: "全局")
        (resSampleView, _) = addSampleSlot(to: sampleRow, title: "当前结果")
        nativePairCard.addSubview(sampleRow)
        NSLayoutConstraint.activate([
            sampleRow.topAnchor.constraint(equalTo: nativePairCard.topAnchor, constant: 6),
            sampleRow.bottomAnchor.constraint(equalTo: nativePairCard.bottomAnchor, constant: -6),
            sampleRow.leadingAnchor.constraint(equalTo: nativePairCard.leadingAnchor, constant: 6),
            sampleRow.trailingAnchor.constraint(equalTo: nativePairCard.trailingAnchor, constant: -6)
        ])
        container.addSubview(nativePairCard)

        // Bottom Floating View Dock
        let dock = DarkCardView(bg: Theme.overlay, border: Theme.lineHi, radius: 12)
        dock.translatesAutoresizingMaskIntoConstraints = false
        let dockRow = makeHStack(spacing: 4, alignment: .centerY)
        viewModeSeg = SegmentedPillControl(items: ["原图", "处理后", "左右分屏"], selected: 1, height: 26, fontSize: 11.5, radius: 9, inset: 2)
        viewModeSeg.bgColor = .clear
        viewModeSeg.showBorder = false
        viewModeSeg.translatesAutoresizingMaskIntoConstraints = false
        viewModeSeg.widthAnchor.constraint(equalToConstant: 186).isActive = true
        viewModeSeg.onSelectionChanged = { [weak self] idx in
            self?.setViewMode(idx == 0 ? 1 : (idx == 1 ? 0 : 2))
        }

        btnPrevStar = DarkButton("‹", style: .dock, fontSize: 13) { [weak self] in self?.jumpBrightStar(-1) }
        btnPrevStar.horizontalPad = 7
        lblStarNav = makeLabel("0/0", size: 11, color: Theme.muted, mono: true)
        btnNextStar = DarkButton("›", style: .dock, fontSize: 13) { [weak self] in self?.jumpBrightStar(1) }
        btnNextStar.horizontalPad = 7

        let bFit = DarkButton("适合", style: .dock, fontSize: 11.5) { [weak self] in self?.endNative(restore: false); self?.viewport.fitViewport() }
        let b100 = DarkButton("100%", style: .dock, fontSize: 11.5) { [weak self] in guard let s = self else { return }; s.endNative(restore: false); s.viewport.setZoomCentered(1.0 * Double(s.divisor)) }
        let b200 = DarkButton("200%", style: .dock, fontSize: 11.5) { [weak self] in guard let s = self else { return }; s.endNative(restore: false); s.viewport.setZoomCentered(2.0 * Double(s.divisor)) }
        let b400 = DarkButton("400%", style: .dock, fontSize: 11.5) { [weak self] in guard let s = self else { return }; s.endNative(restore: false); s.viewport.setZoomCentered(4.0 * Double(s.divisor)) }
        lblZoom = makeLabel("100%", size: 11, weight: .semibold, color: Theme.porcelain, mono: true)
        lblZoom.alignment = .right
        lblZoom.translatesAutoresizingMaskIntoConstraints = false
        lblZoom.widthAnchor.constraint(equalToConstant: 42).isActive = true

        func dockSep() -> NSView {
            let v = NSView(); v.wantsLayer = true; v.layer?.backgroundColor = Theme.line.cgColor
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: 1).isActive = true
            v.heightAnchor.constraint(equalToConstant: 16).isActive = true
            return v
        }

        dockRow.addArrangedSubview(viewModeSeg)
        dockRow.addArrangedSubview(dockSep())
        starNavigation = makeHStack(spacing: 5)
        starNavigation.addArrangedSubview(btnPrevStar)
        starNavigation.addArrangedSubview(makeLabel("亮星", size: 11, color: Theme.dim))
        starNavigation.addArrangedSubview(lblStarNav)
        starNavigation.addArrangedSubview(btnNextStar)
        starNavigation.addArrangedSubview(dockSep())
        dockRow.addArrangedSubview(starNavigation)
        dockRow.addArrangedSubview(bFit)
        dockRow.addArrangedSubview(b100)
        dockRow.addArrangedSubview(b200)
        dockRow.addArrangedSubview(b400)
        dockRow.addArrangedSubview(lblZoom)

        dock.addSubview(dockRow)
        container.addSubview(dock)

        NSLayoutConstraint.activate([
            canvasAddBar.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            canvasAddBar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),

            canvasToolsBar.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            canvasToolsBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),

            renderChip.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            renderChip.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            dragHintChip.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            dragHintChip.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            uPointReadoutChip.topAnchor.constraint(equalTo: container.topAnchor, constant: 52),
            uPointReadoutChip.centerXAnchor.constraint(equalTo: container.centerXAnchor),

            nativePairCard.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            nativePairCard.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -66),

            dock.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
            dock.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            dockRow.topAnchor.constraint(equalTo: dock.topAnchor, constant: 4),
            dockRow.bottomAnchor.constraint(equalTo: dock.bottomAnchor, constant: -4),
            dockRow.leadingAnchor.constraint(equalTo: dock.leadingAnchor, constant: 5),
            dockRow.trailingAnchor.constraint(equalTo: dock.trailingAnchor, constant: -8)
        ])
    }

    private func makeFloatingChip(_ text: String) -> (DarkCardView, NSTextField) {
        let card = DarkCardView(bg: Theme.overlay, border: Theme.lineHi, radius: 10)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.isHidden = true
        let lbl = makeLabel(text, size: 12, color: Theme.porcelain)
        lbl.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            lbl.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            lbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 13),
            lbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -13)
        ])
        return (card, lbl)
    }

    private func addSampleSlot(to host: NSStackView, title: String) -> (NSImageView, NSTextField) {
        let col = makeVStack(spacing: 4, alignment: .centerX)
        let iv = NSImageView()
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.widthAnchor.constraint(equalToConstant: 132).isActive = true
        iv.heightAnchor.constraint(equalToConstant: 96).isActive = true
        let lbl = makeLabel(title, size: 11, color: Theme.porcelain)
        col.addArrangedSubview(iv)
        col.addArrangedSubview(lbl)
        host.addArrangedSubview(col)
        return (iv, lbl)
    }

    private func buildLoadingOverlay(in host: NSView) {
        loadingOverlay = DarkCardView(bg: Theme.mod, border: Theme.lineHi, radius: 16)
        loadingOverlay.translatesAutoresizingMaskIntoConstraints = false
        loadingOverlay.isHidden = true
        let stack = makeVStack(spacing: 12, alignment: .leading)
        let hdr = makeHStack(spacing: 8, alignment: .centerY)
        hdr.addArrangedSubview(makeBrandIconView(size: 24))
        hdr.addArrangedSubview(makeLabel("MingStarSoft", size: 15, weight: .bold, color: Theme.porcelain))
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        hdr.addArrangedSubview(sp)
        loadingPctLabel = makeLabel("0%", size: 16, weight: .semibold, color: Theme.porcelain, mono: true)
        hdr.addArrangedSubview(loadingPctLabel)

        loadingMsgLabel = makeWrappingLabel("正在打开图像…", size: 13, color: Theme.muted)
        loadingProgress = DarkProgressBar()
        loadingProgress.translatesAutoresizingMaskIntoConstraints = false
        btnCancelLoad = DarkButton("取消载入", style: .secondary) { [weak self] in
            guard let self = self else { return }
            if self.isBusyIo { self.ioCancelled = true }
            else if self.initialLoad {
                self.shutdownSession()
                self.source = nil
                self.setProgress(0, message: "已取消载入")
                self.updateSourceBadge()
                self.updateActionButtons()
            }
        }
        let btnRow = makeHStack(spacing: 0, alignment: .centerY)
        let bsp = NSView(); bsp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        btnRow.addArrangedSubview(bsp)
        btnRow.addArrangedSubview(btnCancelLoad)

        stack.addArrangedSubview(hdr)
        stack.addArrangedSubview(loadingMsgLabel)
        stack.addArrangedSubview(loadingProgress)
        stack.addArrangedSubview(btnRow)
        loadingOverlay.addSubview(stack)
        host.addSubview(loadingOverlay)
        NSLayoutConstraint.activate([
            loadingOverlay.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            loadingOverlay.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            loadingOverlay.widthAnchor.constraint(equalToConstant: 404),
            stack.topAnchor.constraint(equalTo: loadingOverlay.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: loadingOverlay.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: loadingOverlay.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: loadingOverlay.trailingAnchor, constant: -22),
            hdr.widthAnchor.constraint(equalTo: stack.widthAnchor),
            loadingMsgLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            loadingProgress.widthAnchor.constraint(equalTo: stack.widthAnchor),
            btnRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    // MARK: - Quick Mode & Manual Mode Panels

    func makeSectionCard(title: String? = nil, tip: String? = nil) -> (card: DarkCardView, body: NSStackView) {
        let card = DarkCardView(bg: Theme.mod, border: Theme.line, radius: 16)
        card.translatesAutoresizingMaskIntoConstraints = false
        let body = makeVStack(spacing: 6, alignment: .leading)
        if let title = title {
            let lbl = makeLabel(title, size: 12.5, weight: .semibold, color: Theme.text)
            if let tip = tip { lbl.toolTip = tip }
            body.addArrangedSubview(lbl)
        }
        card.addSubview(body)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            body.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -11),
            body.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            body.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12)
        ])
        return (card, body)
    }

    private func buildQuickPane(in parent: NSStackView) {
        quickPane = makeVStack(spacing: 10, alignment: .leading)

        // Card 1: Presets + Soft Filter 1-4 + Core Style
        let (preCard, preBody) = makeSectionCard(title: "快速档位预设", tip: "一键切换星点处理预设、柔焦镜 1–4 号直达或紧致/饱满星核风格。")
        let presetRow = makeHStack(spacing: 5, alignment: .centerY)
        presetRow.distribution = .fillEqually
        let pLabels = ["归零", "自然克制", "常规推荐", "浓郁星晕"]
        let pVals = [[0, 0, 0, 100, 100], [35, 35, 35, 105, 100], [50, 50, 50, 112, 100], [65, 75, 80, 145, 125]]
        quickPresetButtons = []
        for i in 0..<4 {
            let v = pVals[i]
            let b = DarkButton(pLabels[i], style: .chip, fontSize: 11.5) { [weak self] in
                self?.applyPreset(sh: v[0], bo: v[1], so: v[2], rg: v[3], sa: v[4], follow: false)
            }
            b.horizontalPad = 4; b.verticalPad = 6
            quickPresetButtons.append(b)
            presetRow.addArrangedSubview(b)
        }
        preBody.addArrangedSubview(presetRow)

        let defBtn = DarkButton("默认参数", style: .chip, fontSize: 11.5) { [weak self] in
            self?.applyPreset(sh: 75, bo: 65, so: 50, rg: 112, sa: 150, follow: false)
        }
        defBtn.toolTip = "缩星 75%、强化 65%、柔焦 50%（2 号镜）。柔焦独立选星。"
        quickPresetButtons.append(defBtn)
        preBody.addArrangedSubview(defBtn)

        let softRow = makeHStack(spacing: 8, alignment: .centerY)
        let softLbl = makeLabel("柔焦镜", size: 12, color: Theme.muted)
        let sp1 = NSView(); sp1.setContentHuggingPriority(.defaultLow, for: .horizontal)
        quickGradeSeg = SegmentedPillControl(items: ["1号", "2号", "3号", "4号"], selected: 1, height: 24, fontSize: 11, radius: 9, inset: 2)
        quickGradeSeg.translatesAutoresizingMaskIntoConstraints = false
        quickGradeSeg.widthAnchor.constraint(equalToConstant: 176).isActive = true
        quickGradeSeg.onSelectionChanged = { [weak self] idx in self?.setGrade(idx, fromQuick: true) }
        softRow.addArrangedSubview(softLbl); softRow.addArrangedSubview(sp1); softRow.addArrangedSubview(quickGradeSeg)
        preBody.addArrangedSubview(softRow)

        let styleRow = makeHStack(spacing: 8, alignment: .centerY)
        let styleLbl = makeLabel("星核风格", size: 12, color: Theme.muted)
        let sp2 = NSView(); sp2.setContentHuggingPriority(.defaultLow, for: .horizontal)
        quickCoreSeg = SegmentedPillControl(items: ["紧致", "饱满"], selected: 0, height: 24, fontSize: 11, radius: 9, inset: 2)
        quickCoreSeg.translatesAutoresizingMaskIntoConstraints = false
        quickCoreSeg.widthAnchor.constraint(equalToConstant: 112).isActive = true
        quickCoreSeg.onSelectionChanged = { [weak self] idx in
            guard let self = self, self.params.coreStyle != idx else { return }
            self.params.coreStyle = idx
            self.updateQuickUiVisuals()
            self.parametersChanged()
        }
        styleRow.addArrangedSubview(styleLbl); styleRow.addArrangedSubview(sp2); styleRow.addArrangedSubview(quickCoreSeg)
        preBody.addArrangedSubview(styleRow)
        for v in [presetRow, defBtn, softRow, styleRow] as [NSView] {
            v.widthAnchor.constraint(equalTo: preBody.widthAnchor).isActive = true
        }
        quickPane.addArrangedSubview(preCard)

        // Card 2: Core Star Parameters Accordion
        quickKnobsCard = AccordionCard(title: "核心星点参数", expanded: true)
        slShrink = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.shrink", label: "银河分区缩星", min: 0, max: 200, val: Double(params.shrink), unit: "%", tip: "银河外强缩压碎星，银河内轻缩保中亮星（上限 200%）。") { [weak self] v in self?.params.shrink = v; self?.updateCollapsibleSummaries() }
        slBoost = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.boost", label: "亮星分级强化", min: 0, max: 100, val: Double(params.boost), unit: "%", tip: "按星等自动分级强化主星，突出星座骨架。") { [weak self] v in self?.params.boost = v; self?.updateCollapsibleSummaries() }
        slSoft = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.soft", label: "光学柔焦强度", min: 0, max: 100, val: Double(params.soft), unit: "%", tip: "50% 对应 2 号柔焦镜，随力度联动星核膨胀与光晕。") { [weak self] v in self?.params.soft = v; self?.updateQuickFilterCoreLocks(); self?.updateCollapsibleSummaries() }
        slCoreStrength = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.coreStrength", label: "星核强度", min: 0, max: 200, val: Double(params.coreStrength), unit: "%", tip: "独立控制叠加星核的亮度。") { [weak self] v in self?.params.coreStrength = v; self?.updateQuickFilterCoreLocks() }
        slCoreBlend = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.coreBlend", label: "核晕过渡", min: 0, max: 100, val: Double(params.coreBlend), unit: "%", tip: "独立控制白芯向彩色光晕渐变的柔和度。") { [weak self] v in self?.params.coreBlend = v }
        slMidResponse = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.midResponse", label: "中暗星响应", min: 0, max: 100, val: Double(params.midResponse), unit: "%", tip: "控制中等与较暗星点的柔焦响应：单张银河调低（20–35%）保持暗空克制，超广角银拱调高（55–80%）拉开中等星层次。") { [weak self] v in self?.params.midResponse = v; if self?.suppressSlider == false { self?.params.opticalKnee = true } }
        slRange = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.range", label: "星晕扩散范围", min: 50, max: 200, val: Double(params.range), unit: "%", tip: "控制外围彩色柔焦光晕的覆盖半径。") { [weak self] v in self?.params.range = v }
        slSat = addQuickSlider(to: quickKnobsCard.bodyStack, id: "q.sat", label: "柔焦星色饱和度", min: 0, max: 200, val: Double(params.sat), unit: "%", tip: "补偿滤色叠加带来的星色变淡。") { [weak self] v in self?.params.sat = v }
        quickPane.addArrangedSubview(quickKnobsCard)

        // Card 3: Quick Switches (Graded / Rescue / Follow)
        let (swCard, swBody) = makeSectionCard()
        let rGraded = makeSwitchRow(title: "按亮度分档缩星", tip: "优先保护主星和次亮星，逐步压低细碎星点。", titleSize: 12.5, bold: true)
        swQuickGraded = rGraded.toggle
        swQuickGraded.onToggled = { [weak self] on in guard let s = self, !s.suppressSlider else { return }; s.params.graded = on; s.parametersChanged() }
        let rRescue = makeSwitchRow(title: "恢复星核颜色", tip: "从未过曝的星肩推断颜色，强度 65%。", titleSize: 12.5, bold: true)
        swQuickRescue = rRescue.toggle
        swQuickRescue.onToggled = { [weak self] on in guard let s = self, !s.suppressSlider else { return }; s.params.rescue = on; s.parametersChanged() }
        let rFollow = makeSwitchRow(title: "柔焦跟随强化蒙版", tip: "仅对强化后的主星施加柔焦，保护银河暗尘埃带通透。", titleSize: 12.5, bold: true)
        swQuickFollow = rFollow.toggle
        swQuickFollow.onToggled = { [weak self] on in guard let s = self, !s.suppressSlider else { return }; s.params.follow = on; s.parametersChanged() }
        for r in [rGraded.container, rRescue.container, rFollow.container] {
            swBody.addArrangedSubview(r)
            r.widthAnchor.constraint(equalTo: swBody.widthAnchor).isActive = true
        }
        quickPane.addArrangedSubview(swCard)

        parent.addArrangedSubview(quickPane)
        for v in [preCard, quickKnobsCard!, swCard] as [NSView] {
            v.widthAnchor.constraint(equalTo: quickPane.widthAnchor).isActive = true
        }
        quickPane.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
    }

    private func addQuickSlider(to host: NSStackView, id: String, label: String, min: Double, max: Double, val: Double, unit: String, tip: String, onSet: @escaping (Int) -> Void) -> ValueSliderRow {
        let row = ValueSliderRow(label: label, min: min, max: max, value: val, unit: unit, precision: 1, tip: tip)
        row.onDragStart = { [weak self] in self?.beginAdjustment(id) }
        row.onDragEnd = { [weak self] in self?.endAdjustment(id) }
        row.onIntChanged = { [weak self] v in
            onSet(v)
            if self?.suppressSlider == false { self?.parametersChanged() }
        }
        host.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: host.widthAnchor).isActive = true
        return row
    }

    private func rowLabel(_ parent: NSStackView, _ title: String, tip: String? = nil) {
        let lbl = makeLabel(title, size: 11.5, weight: .medium, color: Theme.muted)
        if let tip = tip { lbl.toolTip = tip }
        parent.addArrangedSubview(lbl)
    }

    private func segmentedRow(_ parent: NSStackView, _ names: [String], onSelect: @escaping (Int) -> Void) -> SegmentedPillControl {
        let seg = SegmentedPillControl(items: names, selected: 0, height: 26, fontSize: 11.5, radius: 10, inset: 3)
        seg.translatesAutoresizingMaskIntoConstraints = false
        seg.onSelectionChanged = onSelect
        parent.addArrangedSubview(seg)
        seg.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
        return seg
    }

    private func pick(_ parent: NSStackView, key: String, _ names: [String]) {
        belongs[key] = buildingStep
        choices[key] = segmentedRow(parent, names) { [weak self] idx in
            guard let self = self else { return }
            if key == "coreStyle" { self.applyManualCoreStyle(idx) }
            else {
                self.params.detail?[key] = idx
                self.refreshControls()
                self.parametersChanged()
            }
        }
    }

    private func checkOption(_ parent: NSStackView, key: String, label: String, tip: String) {
        belongs[key] = buildingStep
        let r = makeSwitchRow(title: label, tip: tip)
        r.toggle.onToggled = { [weak self] on in
            guard let self = self, !self.suppressSlider else { return }
            self.params.detail?[key] = on ? 1 : 0
            self.refreshControls()
            self.parametersChanged()
        }
        parent.addArrangedSubview(r.container)
        r.container.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
        checks[key] = r.toggle
    }

    private func section(_ parent: NSStackView, key: String) -> NSStackView {
        let s = makeVStack(spacing: 6, alignment: .leading)
        parent.addArrangedSubview(s)
        s.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
        sections[key] = s
        return s
    }

    func knob(_ parent: NSStackView, key: String, label: String, unit: String, tip: String) {
        belongs[key] = buildingStep
        let range = spec.controls[key] ?? [0, 100, 50]
        let isTenth = (unit == "×" || key == "cut" || key == "threshold")
        let row = ValueSliderRow(label: label, min: Double(range[0]), max: Double(range[1]), value: Double(range[2]), unit: unit, precision: 1, tip: tip)
        if isTenth {
            row.customFormatter = { v in String(format: "%.1f%@", Double(v) / 10.0, unit) }
            row.updateLabel()
        } else if key == "limit" {
            row.customFormatter = { v in v <= 0 ? "自适应" : "\(v) 颗" }
            row.updateLabel()
        }
        row.onDragStart = { [weak self] in self?.beginAdjustment("k." + key) }
        row.onDragEnd = { [weak self] in self?.endAdjustment("k." + key) }
        row.onIntChanged = { [weak self] v in
            guard let self = self, !self.suppressSlider else { return }
            self.params.detail?[key] = v
            if Self.levelKeys.contains(key) {
                if self.params.detail?["sky"] != 3 {
                    self.params.detail?["sky"] = 3
                    self.choices["sky"]?.setSelectedIndex(3, silent: true)
                }
                if key == "black" || key == "white" {
                    let b = self.params.detail?["black"] ?? 20
                    let w = self.params.detail?["white"] ?? 60
                    if w < b + 5 { self.params.detail?["white"] = b + 5 }
                    self.refreshControls()
                }
            }
            if key == "rescue" { self.knobs["colorBlend"]?.isEnabled = v > 0 }
            if key == "midResponse" { self.params.opticalKnee = true }
            if key == "swell" || key == "coreStrength" { self.updateManualFilterCoreLocks() }
            if key == "amount" || key == "size" || key == "swell" { self.showGrade() }
            self.updateCollapsibleSummaries()
            self.parametersChanged()
        }
        parent.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
        knobs[key] = row
    }

    private func buildManualPane(in parent: NSStackView) {
        manualPane = makeVStack(spacing: 10, alignment: .leading)
        manualPane.isHidden = true

        stepSeg = SegmentedPillControl(items: ["① 分区缩星", "② 亮星强化", "③ 光学柔焦"], selected: 0, height: 32, fontSize: 11.5, radius: 14, inset: 4)
        stepSeg.bgColor = Theme.mod
        stepSeg.translatesAutoresizingMaskIntoConstraints = false
        stepSeg.onSelectionChanged = { [weak self] idx in self?.goToStep(idx + 1) }
        manualPane.addArrangedSubview(stepSeg)
        stepSeg.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true

        filterPanel = FilterPanel(owner: self)
        manualPane.addArrangedSubview(filterPanel)
        filterPanel.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true

        zoneViewSeg = segmentedRow(manualPane, ["缩星效果", "银河蒙版", "保护蒙版"]) { [weak self] i in self?.inspectMask(i) }
        zoneScopeSeg = segmentedRow(manualPane, ["滤镜参数", "子蒙版"]) { [weak self] i in self?.showMaskInspector(local: i == 1) }
        scopeSeg = SegmentedPillControl(items: ["滤镜参数", "子蒙版"], selected: 0, height: 29, fontSize: 11.5, radius: 12, inset: 4)
        scopeSeg.bgColor = Theme.mod
        scopeSeg.isHidden = true
        scopeSeg.translatesAutoresizingMaskIntoConstraints = false
        scopeSeg.onSelectionChanged = { [weak self] i in self?.showMaskInspector(local: i == 1) }
        manualPane.addArrangedSubview(scopeSeg)
        scopeSeg.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true
        rangeSummary.isHidden = true
        manualPane.addArrangedSubview(rangeSummary)
        rangeSummary.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true

        let s1 = makeVStack(spacing: 10, alignment: .leading)
        let s2 = makeVStack(spacing: 10, alignment: .leading)
        let s3 = makeVStack(spacing: 10, alignment: .leading)
        stepPages = [s1, s2, s3]
        for p in stepPages {
            manualPane.addArrangedSubview(p)
            p.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true
        }

        // ---- STEP 1: 分区缩星 ----
        buildingStep = 1
        for prefix in ["inY", "outY"] { for i in 1...4 { belongs["\(prefix)\(i)"] = 1 } }

        let (s1MaskCard, s1m) = makeSectionCard(title: "银河范围与视图", tip: "白色为银河内（轻缩），黑色为银河外（强缩）。")
        rowLabel(s1m, "银河范围")
        pick(s1m, key: "sky", ["自动", "夏银拱", "冬银拱", "手动"])
        let levels = section(s1m, key: "levels")
        knob(levels, key: "black", label: "银河范围（黑场）", unit: "%", tip: "提高黑场可收缩银河白区范围。")
        knob(levels, key: "smooth", label: "蒙版羽化平滑", unit: "", tip: "加大羽化使银河内外过渡更柔和。")
        levelsAdvSection = DarkDisclosureSection(title: "高级色阶微调（白场 / 中间调 / 去渐变）", expanded: false)
        knob(levelsAdvSection.bodyStack, key: "white", label: "色阶白场", unit: "%", tip: "降低白场可扩大银河白区覆盖。")
        knob(levelsAdvSection.bodyStack, key: "gamma", label: "中间调", unit: "%", tip: "调整银河边界过渡斜率。")
        knob(levelsAdvSection.bodyStack, key: "grad", label: "去渐变", unit: "%", tip: "减弱低空光害与气辉对银河蒙版的干扰。")
        levels.addArrangedSubview(levelsAdvSection)
        levelsAdvSection.widthAnchor.constraint(equalTo: levels.widthAnchor).isActive = true
        s1.addArrangedSubview(s1MaskCard)

        let (s1ProtCard, s1p) = makeSectionCard(title: "星点保护", tip: "按局部星点疏密动态保护主星与细星。")
        pick(s1p, key: "profile", ["自动", "C 主星", "D 细星", "关闭"])
        knob(section(s1p, key: "balance"), key: "balance", label: "疏密平衡", unit: "%", tip: "越高越偏重保留密集区域的细星。")
        s1.addArrangedSubview(s1ProtCard)

        step1Card = AccordionCard(title: "缩星强度", expanded: true)
        let strengthBody = step1Card.bodyStack
        belongs["inCurveMode"] = 1
        belongs["outCurveMode"] = 1
        curveRegionsSeg = segmentedRow(strengthBody, ["银河内", "银河外"]) { [weak self] i in
            self?.curveRegion = i
            self?.curvePlot.resetSelection()
            self?.syncCurvePlot()
        }
        curveModesSeg = segmentedRow(strengthBody, ["强度滑块", "自定义曲线"]) { [weak self] mode in
            guard let self = self, self.curveMode(self.curveRegion) != mode else { return }
            self.params.detail?[self.curveRegion == 0 ? "inCurveMode" : "outCurveMode"] = mode
            self.curvePlot.resetSelection()
            self.syncCurvePlot()
            self.updateCollapsibleSummaries()
            self.parametersChanged()
        }
        curveModeNotice = makeWrappingLabel("旧工程保留了滑块与曲线的叠加。选择上方任一方式后，本区只使用该项。")
        strengthBody.addArrangedSubview(curveModeNotice)
        curveModeNotice.widthAnchor.constraint(equalTo: strengthBody.widthAnchor).isActive = true
        knob(section(strengthBody, key: "innerSlider"), key: "inner", label: "银河内缩星", unit: "%", tip: "银河亮区内的缩星力度（0–200%）。")
        knob(section(strengthBody, key: "outerSlider"), key: "outer", label: "银河外缩星", unit: "%", tip: "银河暗空外的缩星力度（0–200%）。")
        let cb = section(strengthBody, key: "customCurve")
        let plotFrame = DarkCardView(bg: Theme.canvasBg, border: Theme.line, radius: 10)
        plotFrame.translatesAutoresizingMaskIntoConstraints = false
        curvePlot = CurvePlotView()
        curvePlot.translatesAutoresizingMaskIntoConstraints = false
        plotFrame.addSubview(curvePlot)
        NSLayoutConstraint.activate([
            curvePlot.topAnchor.constraint(equalTo: plotFrame.topAnchor, constant: 2),
            curvePlot.bottomAnchor.constraint(equalTo: plotFrame.bottomAnchor, constant: -2),
            curvePlot.leadingAnchor.constraint(equalTo: plotFrame.leadingAnchor, constant: 2),
            curvePlot.trailingAnchor.constraint(equalTo: plotFrame.trailingAnchor, constant: -2),
            curvePlot.widthAnchor.constraint(equalToConstant: 276),
            curvePlot.heightAnchor.constraint(equalToConstant: 276)
        ])
        let plotWrap = makeHStack(spacing: 0, alignment: .centerY)
        let plL = NSView(); plL.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let plR = NSView(); plR.setContentHuggingPriority(.defaultLow, for: .horizontal)
        plotWrap.addArrangedSubview(plL); plotWrap.addArrangedSubview(plotFrame); plotWrap.addArrangedSubview(plR)
        plL.widthAnchor.constraint(equalTo: plR.widthAnchor).isActive = true
        cb.addArrangedSubview(plotWrap)
        plotWrap.widthAnchor.constraint(equalTo: cb.widthAnchor).isActive = true

        curveReadingLabel = makeLabel("初始直线 · 点曲线任意处添加控制点", size: 11, color: Theme.muted, mono: true)
        curveReadingLabel.alignment = .center
        cb.addArrangedSubview(curveReadingLabel)
        curveReadingLabel.widthAnchor.constraint(equalTo: cb.widthAnchor).isActive = true

        let btnResetCurve = DarkButton("重置本区曲线", style: .chip, fontSize: 11.5) { [weak self] in
            guard let self = self else { return }
            self.setUserCurve(self.curveRegion, nil)
            self.curvePlot.resetSelection()
            self.syncCurvePlot()
            self.parametersChanged()
        }
        cb.addArrangedSubview(btnResetCurve)
        btnResetCurve.widthAnchor.constraint(equalTo: cb.widthAnchor).isActive = true

        curvePlot.onReadingChanged = { [weak self] txt in self?.curveReadingLabel.stringValue = txt }
        curvePlot.onPointsChanged = { [weak self] pts, live in
            guard let self = self else { return }
            self.setUserCurve(self.curveRegion, pts)
            if live {
                self.beginAdjustment("curve")
                self.parametersChanged()
            }
        }
        curvePlot.onCommit = { [weak self] in
            guard let self = self else { return }
            if self.dragOwnerId == "curve" { self.endAdjustment("curve") }
            else { self.parametersChanged() }
        }

        let mg = section(strengthBody, key: "magnitude")
        for custom in [false, true] {
            let prefix = custom ? "curveMag" : "mag"
            let group = section(mg, key: prefix + "Group")
            checkOption(group, key: custom ? "curveGraded" : "graded", label: custom ? "曲线 · 按亮度分档缩星" : "滑块 · 按亮度分档缩星", tip: "按原始星表调节保护。100% 沿用原保护，越低越保留星点。同一滤镜内使用此方式的区域共享分档。")
            let bands = section(group, key: prefix + "Levels")
            knob(bands, key: prefix + "Main", label: "主星", unit: "%", tip: "最高亮度一档，向左保护星核。")
            knob(bands, key: prefix + "Bright", label: "次亮星", unit: "%", tip: "调节亮星与主星的层次。")
            knob(bands, key: prefix + "Middle", label: "中亮星", unit: "%", tip: "调节中等亮度星点的缩星力度。")
            knob(bands, key: prefix + "Fine", label: "普通细星", unit: "%", tip: "保留银河内部与外围原有的疏密差。")
            knob(bands, key: prefix + "Dust", label: "极暗碎星", unit: "%", tip: "只调整已检测星点的保护程度。")
        }
        rowLabel(strengthBody, "星点混合模式")
        pick(strengthBody, key: "sblend", ["自动", "线性减淡", "滤色", "变亮"])
        s1.addArrangedSubview(step1Card)
        for v in [s1MaskCard, s1ProtCard, step1Card!] as [NSView] {
            v.widthAnchor.constraint(equalTo: s1.widthAnchor).isActive = true
        }

        // ---- STEP 2: 亮星强化 ----
        buildingStep = 2
        let (s2Card, s2s) = makeSectionCard(title: "星核风格与选星", tip: "紧致保留星色轮廓；饱满增强白芯与内肩。")
        boostViewSeg = segmentedRow(s2s, ["强化效果", "强化蒙版"]) { [weak self] i in self?.inspectMask(i == 1 ? 3 : 0) }
        rowLabel(s2s, "星核风格")
        pick(s2s, key: "coreStyle", ["紧致", "饱满"])
        rowLabel(s2s, "选星蒙版")
        pick(s2s, key: "blackMask", ["自动圆斑", "纯黑手刷"])
        s2.addArrangedSubview(s2Card)
        rangePanels[2] = StarRangePanel(owner: self, parent: s2, step: 2)

        step2Card = AccordionCard(title: "核心星点参数", expanded: true)
        knob(step2Card.bodyStack, key: "opacity", label: "强化组不透明度", unit: "%", tip: "控制整个星点强化组的最终混合强度。")
        knob(step2Card.bodyStack, key: "layers", label: "复制叠层", unit: " 层", tip: "堆叠星点强化层数，越多主星越醒目。")
        rowLabel(step2Card.bodyStack, "混合模式")
        pick(step2Card.bodyStack, key: "bmode", ["滤色", "线性减淡", "颜色减淡", "变亮"])
        knob(step2Card.bodyStack, key: "core", label: "星核强化", unit: "%", tip: "紧致上限 100%，饱满上限 200%。")
        knob(step2Card.bodyStack, key: "keep", label: "高光保色", unit: "%", tip: "压制高光溢出，防止彩星被强化成纯白。")
        let autoSec = section(step2Card.bodyStack, key: "auto")
        let legacyBoost = section(autoSec, key: "boostLegacy")
        knob(legacyBoost, key: "cut", label: "亮星门槛", unit: "", tip: "越低入选强化星点越多。")
        knob(legacyBoost, key: "limit", label: "最多点亮", unit: " 颗", tip: "0 为自适应（按亮星门槛全天收录，最高 20000 颗）。")
        knob(autoSec, key: "grade", label: "星等分级", unit: "%", tip: "拉开特亮主星与中亮星的蒙版灰度层次。")
        knob(autoSec, key: "radius", label: "圆斑半径", unit: "×", tip: "相对星体半径的蒙版羽化范围。")
        knob(autoSec, key: "strength", label: "蒙版强度", unit: "%", tip: "自动圆斑蒙版的整体不透明度上限。")
        s2.addArrangedSubview(step2Card)
        for v in [s2Card, step2Card!] as [NSView] { v.widthAnchor.constraint(equalTo: s2.widthAnchor).isActive = true }

        // ---- STEP 3: 光学柔焦 ----
        buildingStep = 3
        // Retain the saved model key without offering legacy models for new work.
        belongs["model"] = buildingStep
        let (s3ModelCard, s3m) = makeSectionCard()
        legacyOptics = makeLabel("", size: 11.5, color: Theme.muted)
        legacyOptics.toolTip = "保留已保存的光学模型和参数。添加新滤镜可使用柔焦镜。"
        s3m.addArrangedSubview(legacyOptics)
        let filterGrades = section(s3m, key: "filterGrades")
        rowLabel(filterGrades, "柔焦镜档位")
        gradeSeg = segmentedRow(filterGrades, ["1 号", "2 号", "3 号", "4 号"]) { [weak self] i in self?.setGrade(i, fromQuick: false) }
        s3.addArrangedSubview(s3ModelCard)

        let (s3FollowCard, s3f) = makeSectionCard()
        checkOption(s3f, key: "follow", label: "柔焦跟随强化蒙版", tip: "仅对第 ② 步强化蒙版内的主星施加柔焦。")
        s3.addArrangedSubview(s3FollowCard)
        rangePanels[3] = StarRangePanel(owner: self, parent: s3, step: 3)

        step3Card = AccordionCard(title: "核心星点参数", expanded: true)
        let filterSec = section(step3Card.bodyStack, key: "filter")
        knob(filterSec, key: "swell", label: "星核膨胀", unit: "%", tip: "控制柔焦镜叠加星核的大小。")
        knob(filterSec, key: "coreStrength", label: "星核强度", unit: "%", tip: "控制叠加白芯亮度。")
        knob(filterSec, key: "coreBlend", label: "核晕过渡", unit: "%", tip: "控制白芯到彩色光晕的渐变柔和度。")
        knob(filterSec, key: "midResponse", label: "中暗星响应", unit: "%", tip: "控制中等与较暗星点的柔焦响应：单张银河调低（20–35%）保持暗空克制，超广角银拱调高（55–80%）拉开中等星层次。")
        knob(step3Card.bodyStack, key: "amount", label: "柔焦强度", unit: "%", tip: "整体光学柔焦能量强度。")
        knob(step3Card.bodyStack, key: "size", label: "扩散范围", unit: "%", tip: "外围彩色光晕的扩散半径倍率。")
        knob(section(step3Card.bodyStack, key: "softLegacy"), key: "threshold", label: "亮星门槛", unit: "", tip: "越低入选柔焦的中亮星越多。")
        knob(step3Card.bodyStack, key: "rescue", label: "星核保色", unit: "%", tip: "依据未过曝星肩估色校正白核，0% 关闭。")
        knob(step3Card.bodyStack, key: "colorBlend", label: "核晕色彩过渡", unit: "%", tip: "调节星核保色与周围星晕的衔接范围。")
        knob(step3Card.bodyStack, key: "sat", label: "星晕饱和度", unit: "%", tip: "补偿滤色叠加带来的色彩稀释。")
        knob(section(step3Card.bodyStack, key: "transition"), key: "transition", label: "中亮星过渡", unit: "%", tip: "跟随蒙版时向中亮星延展柔和光晕的平滑度。")
        let psfSec = section(step3Card.bodyStack, key: "psf")
        checkOption(psfSec, key: "lock", label: "锁定星核", tip: "PSF 模式下保护原星核不被光晕反冲发白。")
        checkOption(psfSec, key: "adaptive", label: "自适应星肩", tip: "已有自然星晕的亮星自动减量。")
        knob(section(step3Card.bodyStack, key: "far"), key: "far", label: "远晕占比", unit: "%", tip: "经典柔焦外围大半径弥散光占比。")
        knob(step3Card.bodyStack, key: "tint", label: "光晕保色", unit: "%", tip: "提高保色保留星点固有色相。")
        knob(step3Card.bodyStack, key: "comp", label: "背景补偿", unit: "%", tip: "根据银心高亮背景自动补偿滤色衰减。")
        checkOption(step3Card.bodyStack, key: "repair", label: "修复星晕断层", tip: "自动评估亮星边缘陡降并修补过渡与偏色。")
        rowLabel(step3Card.bodyStack, "柔焦混合模式")
        pick(step3Card.bodyStack, key: "smode", ["滤色", "线性减淡", "颜色减淡", "变亮"])
        s3.addArrangedSubview(step3Card)
        for v in [s3ModelCard, s3FollowCard, step3Card!] as [NSView] { v.widthAnchor.constraint(equalTo: s3.widthAnchor).isActive = true }

        // U Point Local Panel (shared across Step 1 Zone / Step 2 Boost / Step 3 Soft)
        buildPhotoPanel()
        buildUPointPanel(in: manualPane)

        // Reset actions card
        let (actCard, actBody) = makeSectionCard()
        let actRow = makeHStack(spacing: 6, alignment: .centerY)
        actRow.distribution = .fillEqually
        let btnResetStep = DarkButton("重置当前滤镜", style: .chip, fontSize: 11.5) { [weak self] in self?.resetManual(all: false) }
        btnFromQuick = DarkButton("从快速参数开始", style: .chip, fontSize: 11.5) { [weak self] in self?.resetManual(all: true) }
        actRow.addArrangedSubview(btnResetStep)
        actRow.addArrangedSubview(btnFromQuick)
        actBody.addArrangedSubview(actRow)
        actRow.widthAnchor.constraint(equalTo: actBody.widthAnchor).isActive = true
        manualPane.addArrangedSubview(actCard)
        actCard.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true

        parent.addArrangedSubview(manualPane)
        manualPane.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
    }

    private func buildHistoryDrawer() {
        historyCard = AccordionCard(title: "工程与调整历史", expanded: false, showCountBadge: true)
        let projRow = makeHStack(spacing: 6, alignment: .centerY)
        projRow.distribution = .fillEqually
        btnOpenProject = DarkButton("打开 .msf", style: .chip, fontSize: 11.5) { [weak self] in self?.openProjectDialog() }
        btnSaveProject = DarkButton("保存工程", style: .chip, fontSize: 11.5) { [weak self] in self?.beginSaveProject() }
        projRow.addArrangedSubview(btnOpenProject)
        projRow.addArrangedSubview(btnSaveProject)
        historyCard.bodyStack.addArrangedSubview(projRow)
        projRow.widthAnchor.constraint(equalTo: historyCard.bodyStack.widthAnchor).isActive = true

        historyEmptyLabel = makeLabel("完成首次预览后，调整记录会显示在这里。", size: 11.5, color: Theme.muted)
        historyCard.bodyStack.addArrangedSubview(historyEmptyLabel)

        historyScroll = NSScrollView()
        historyScroll.translatesAutoresizingMaskIntoConstraints = false
        historyScroll.drawsBackground = false
        historyScroll.hasVerticalScroller = true
        historyScroll.autohidesScrollers = true
        historyScroll.heightAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
        let hDoc = FlippedView()
        hDoc.translatesAutoresizingMaskIntoConstraints = false
        historyListStack = makeVStack(spacing: 3, alignment: .leading)
        hDoc.addSubview(historyListStack)
        historyScroll.documentView = hDoc
        NSLayoutConstraint.activate([
            historyListStack.topAnchor.constraint(equalTo: hDoc.topAnchor),
            historyListStack.bottomAnchor.constraint(equalTo: hDoc.bottomAnchor),
            historyListStack.leadingAnchor.constraint(equalTo: hDoc.leadingAnchor),
            historyListStack.trailingAnchor.constraint(equalTo: hDoc.trailingAnchor),
            hDoc.widthAnchor.constraint(equalTo: historyScroll.contentView.widthAnchor)
        ])
        historyCard.bodyStack.addArrangedSubview(historyScroll)
        historyScroll.widthAnchor.constraint(equalTo: historyCard.bodyStack.widthAnchor).isActive = true
        historyScroll.isHidden = true
    }

    // MARK: - File Menu & Dialog Actions

    @objc func showFileMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ key: String = "", enabled: Bool = true, action: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(menuActionThunk(_:)), keyEquivalent: key)
            item.target = self
            item.isEnabled = enabled
            item.representedObject = action
            menu.addItem(item)
        }
        let busy = isBusyIo || isRendering || dragOwnerId != nil || liveInFlight || viewport.draggingUPoint
        add("单张照片 · 通用柔焦…", enabled: !busy) { [weak self] in self?.openPhoto() }
        add("从 PS 单图层打开柔焦", enabled: !busy) { [weak self] in self?.beginReadFromPhotoshop(photo: true) }
        add("单张原图 · 反卷积与去星 (Lab)", enabled: !busy) { [weak self] in self?.showLab(inputPath: nil, fromPs: false) }
        add("从 Photoshop 读取当前文档", enabled: !busy) { [weak self] in self?.beginReadFromPhotoshop() }
        add("打开双 TIFF（原图 + 去星）…", enabled: !busy) { [weak self] in self?.promptOpenTiffPair() }
        add("打开 .msf 工程…", enabled: !busy) { [weak self] in self?.openProjectDialog() }
        add("保存 .msf 工程…", enabled: canExport) { [weak self] in self?.beginSaveProject() }
        if !photoMode { add("个人预设…  ⇧⌘P", enabled: canExport) { [weak self] in self?.showPersonalPresets() } }
        menu.addItem(.separator())
        if !photoMode { add("新建独立 PS 分层文档", enabled: canExport) { [weak self] in self?.beginWriteToPhotoshop(newDoc: true) } }
        add("导出 16 位成片 TIFF…", enabled: canExport) { [weak self] in self?.beginExportTiff() }
        menu.addItem(.separator())
        add("性能与临时目录…", enabled: true) { [weak self] in self?.showPerformanceSheet() }
        add("指定 Photoshop 路径…", enabled: true) { [weak self] in self?.browsePhotoshopApp() }

        let pt = NSPoint(x: 0, y: -4)
        menu.popUp(positioning: nil, at: pt, in: btnFileMenu)
    }

    @objc private func menuActionThunk(_ sender: NSMenuItem) {
        (sender.representedObject as? () -> Void)?()
    }

    func showLab(inputPath: String?, fromPs: Bool) {
        guard !isBusyIo && !isRendering && dragOwnerId == nil && !liveInFlight && !viewport.draggingUPoint else { return }
        let ctrl = LabWindowController(psBridge: ps, hostSource: source, hostJobDir: jobDir, inputPath: inputPath, fromPs: fromPs)
        ctrl.onEnterEditor = { [weak self] readyDir, info in
            self?.openLabResult(preparedDir: readyDir, info: info)
        }
        labController = ctrl
        ctrl.showWindow(nil)
        ctrl.window?.makeKeyAndOrderFront(nil)
    }

    func openLabResult(preparedDir: URL, info: SourceInfo) {
        _ = startJob(prepared: preparedDir)
        source = info
        let initial = RenderParams()
        initial.manual = true
        initial.step = 1
        initial.opticalKnee = true
        initial.detail = spec.controls.mapValues { $0[2] }
        restoreAdjustment(initial, index: -1, render: false)
        setViewMode(0)
        startWorkerAndInitialRender()
    }

    func browsePhotoshopApp() {
        let panel = NSOpenPanel()
        panel.title = "选择 Adobe Photoshop.app"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = allowedTypes(["app"])
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            ps.photoshopAppURL = url
            try? FileManager.default.createDirectory(at: AppPaths.dataRoot, withIntermediateDirectories: true)
            try? url.path.write(to: AppPaths.psPathFile, atomically: true, encoding: .utf8)
            setProgress(progressBar.doubleValue, message: "已记住 Photoshop 路径：\(url.path)")
        }
    }

    func openPhoto() {
        let panel = NSOpenPanel()
        panel.title = "通用柔焦 · 打开单张照片"
        panel.allowedContentTypes = allowedTypes(["jpg", "jpeg", "png", "tif", "tiff"])
        if panel.runModal() == .OK, let url = panel.url {
            beginLoadTiffPair(firstPath: url.path, bgPath: "", firstIsStars: false, screenMode: false, photo: true)
        }
    }

    private func setSourceMode() {
        let photo = photoMode
        if photo || params.photo {
            params.photo = photo
            params.manual = photo
            params.step = 1
            params.detail = photo ? spec.controls.mapValues { $0[2] } : nil
            params.filters.removeAll()
            params.inCurve = nil; params.outCurve = nil
            params.zoneMasks = nil; params.localMasks = nil; params.boostMasks = nil
            uPointActiveId = nil; scopeChoice[1] = nil; showStarHits = false
            if photo { ensureFilter() }
        }
        photoTitle.isHidden = !photo
        modeSeg.isHidden = photo
        starNavigation.isHidden = photo
        chkUseGpu.isHidden = photo
        let local = source?.fromPhotoshop == false
        btnWritePs.title = local ? (photo ? "导出到 PS  ↗" : "分层导出到 PS  ↗") : (photo ? "返回 PS 新图层  ↗" : "分层返回 PS  ↗")
        btnWritePs.toolTip = local ? "在 Photoshop 中新建独立的 16 位文档。" : (photo ? "返回 Photoshop 新图层。" : "分层写回 Photoshop。")
        refreshControls()
    }

    private func buildPhotoPanel() {
        let pane = makeVStack(spacing: 10)
        photoPane = pane
        pane.isHidden = true
        manualPane.addArrangedSubview(pane)
        pane.widthAnchor.constraint(equalTo: manualPane.widthAnchor).isActive = true
        let (lookCard, lookBody) = makeSectionCard(title: "柔焦效果")
        for row in 0..<2 {
            let stack = makeHStack(spacing: 5)
            stack.distribution = .fillEqually
            for col in 0..<3 {
                let index = row * 3 + col
                let button = DarkButton(RenderParams.looks[index], style: .chip, fontSize: 11.5) { [weak self] in
                    guard let self, self.photoMode, self.params.detail?["pfStyle"] != index else { return }
                    self.params.detail?["pfStyle"] = index
                    self.refreshControls()
                    self.parametersChanged()
                }
                photoLooks.append(button)
                stack.addArrangedSubview(button)
            }
            lookBody.addArrangedSubview(stack)
            stack.widthAnchor.constraint(equalTo: lookBody.widthAnchor).isActive = true
        }
        photoHelp = makeWrappingLabel("", size: 11.5, color: Theme.muted)
        lookBody.addArrangedSubview(photoHelp)
        photoHelp.widthAnchor.constraint(equalTo: lookBody.widthAnchor).isActive = true
        let light = AccordionCard(title: "光线与扩散", expanded: true)
        let color = AccordionCard(title: "影调与颜色", expanded: true)
        buildingStep = 0
        knob(light.bodyStack, key: "pfAmount", label: "效果强度", unit: "%", tip: "0% 完整保留输入像素。")
        knob(light.bodyStack, key: "pfRadius", label: "扩散范围", unit: "", tip: "随画面长边缩放。")
        knob(light.bodyStack, key: "pfGate", label: "高光门槛", unit: "%", tip: "向右只让更亮的光源产生扩散。")
        knob(light.bodyStack, key: "pfKnee", label: "过渡柔和度", unit: "%", tip: "减弱亮度门槛附近的突变。")
        knob(section(light.bodyStack, key: "photoAngle"), key: "pfAngle", label: "光线角度", unit: "°", tip: "0° 代表水平光带。")
        knob(section(light.bodyStack, key: "photoRays"), key: "pfRays", label: "光芒轴数", unit: "", tip: "每轴产生一对光芒。")
        knob(color.bodyStack, key: "pfBlack", label: "暗部保护", unit: "%", tip: "避免暗部和黑位被过度提亮。")
        knob(color.bodyStack, key: "pfColor", label: "光晕饱和度", unit: "%", tip: "改变扩散光的色彩。")
        knob(color.bodyStack, key: "pfWarm", label: "冷暖偏移", unit: "", tip: "向左偏冷，向右偏暖。")
        for view in [lookCard, light, color] as [NSView] {
            pane.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: pane.widthAnchor).isActive = true
        }
    }

    private func showPhotoPanel(_ d: [String: Int]) {
        stepSeg.isHidden = photoMode
        btnFromQuick.isHidden = photoMode
        photoPane.isHidden = !photoMode
        guard photoMode else { return }
        let style = max(0, min(5, d["pfStyle"] ?? 0))
        for (i, button) in photoLooks.enumerated() { button.isActive = style == i }
        photoHelp.stringValue = ["高光柔和渗开，保留物体轮廓。", "拉宽光源周围的光晕，适合逆光与夜景。",
            "柔化亮部边缘，保留暗部细节。", "轻抬阴影，降低反差。", "沿一个方向拉长点光源。", "将高光沿多条轴线展开。"][style]
        sections["photoAngle"]?.isHidden = style < 4
        sections["photoRays"]?.isHidden = style != 5
    }

    func openProjectDialog() {
        let panel = NSOpenPanel()
        panel.title = "打开 .msf / .starsoft 工程"
        panel.allowedContentTypes = allowedTypes(["msf", "starsoft"])
        if panel.runModal() == .OK, let url = panel.url {
            beginOpenProject(url: url)
        }
    }

    // MARK: - Session & IO Flows

    func startJob(prepared: URL?) -> URL {
        shutdownSession()
        ioCancelled = false
        source = nil
        viewport.beforeImage = nil; viewport.afterImage = nil
        viewport.preBoostImage = nil; viewport.preSoftImage = nil
        params.quickLimit = 0; params.opticalKnee = true; maskPresets = nil; resolvedMaskOpt = nil
        setDeviceStatus("", "")
        setProgress(0, message: "正在打开图像…")
        ready = false; initialLoad = false; revision += 1; renderQueued = false; historyIndex = -1
        historyEntries = []; rebuildHistoryRows()
        brightStars = []; starIdx = -1; lblStarNav.stringValue = "0/0"
        lblCacheInfo.stringValue = ""; lblDocBadge.stringValue = "正在打开…"
        try? FileManager.default.createDirectory(at: AppPaths.jobsRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: AppPaths.catalogRoot, withIntermediateDirectories: true)
        let dir = prepared ?? (try? AppPaths.newJobDirectory()) ?? AppPaths.jobsRoot.appendingPathComponent(UUID().uuidString)
        jobDir = dir
        updateActionButtons()
        return dir
    }

    func shutdownSession() {
        debounceTimer?.invalidate(); debounceTimer = nil
        dragOwnerId = nil; dragNeedsRender = false; awaitDragResult = false
        redoBranch.removeAll()
        endNative(restore: false); endSoftPreview()
        viewport.liveImage = nil; viewport.showLiveCurveOrSoft = false
        clearPicker()
        uPointAddKind = nil; uPointCounts.removeAll()
        holdBefore = false; viewport.finishPan(); viewport.finishUPointDrag(commit: false)
        preBoostVersion = 0; preSoftVersion = 0; displayFrame = 0
        softStage = false; renderStep = 3; divisor = 1
        closeMaskPreview()
        liveInFlight = false; livePending = false
        ioCancelled = true
        worker.stop()
        ready = false; revision += 1
        if let old = jobDir {
            jobDir = nil
            let af = old.appendingPathComponent("active.txt")
            if FileManager.default.fileExists(atPath: af.path) {
                try? "closed".write(to: af, atomically: true, encoding: .utf8)
            }
            try? FileManager.default.removeItem(at: old)
        }
    }

    func beginOpenProject(url: URL) {
        guard !isBusyIo && !isRendering else { return }
        isBusyIo = true; ioCancelled = false; updateActionButtons()
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let dir = self.startJob(prepared: nil)
                self.setProgress(10, message: "正在读取工程快照与参数历史…")
                let src = try await Task.detached {
                    try ProjectIO.open(dir: dir, path: url, isCancelled: { self.ioCancelFlag.value })
                }.value
                if self.ioCancelled { throw CancellationError() }
                self.source = src
                self.isBusyIo = false
                self.startWorkerAndInitialRender()
            } catch is CancellationError {
                self.setProgress(0, message: "打开已取消。")
                self.isBusyIo = false; self.updateActionButtons()
            } catch {
                self.setProgress(0, message: "打开工程失败。")
                self.isBusyIo = false; self.updateActionButtons()
                self.showNotice(title: "MingStarSoft", message: error.localizedDescription)
            }
        }
    }

    func beginSaveProject() {
        guard canExport, let dir = jobDir, let src = source else { return }
        let panel = NSSavePanel()
        panel.title = "保存 .msf 工程"
        panel.allowedContentTypes = allowedTypes(["msf"])
        panel.nameFieldStringValue = "\(src.docName).msf"
        guard panel.runModal() == .OK, let dest = panel.url, canExport else { return }
        isBusyIo = true; ioCancelled = false; updateActionButtons()
        setProgress(25, message: "正在保存源图像和调整历史…")
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let ext = dest.pathExtension.lowercased()
                guard ext == "msf" || ext == "starsoft" else {
                    throw StarSoftError("请使用 .msf 文件扩展名。")
                }
                try await Task.detached {
                    try ProjectIO.save(dir: dir, destination: dest, isCancelled: { self.ioCancelFlag.value })
                }.value
                src.projectPath = dest.path
                self.setProgress(100, message: "工程已保存  \(dest.path)")
            } catch is CancellationError {
                self.setProgress(0, message: "保存已取消。")
            } catch {
                self.setProgress(0, message: "保存工程失败。")
                self.showNotice(title: "MingStarSoft", message: error.localizedDescription)
            }
            self.isBusyIo = false; self.updateActionButtons()
        }
    }

    func beginReadFromPhotoshop(photo: Bool = false) {
        guard !isBusyIo && !isRendering else { return }
        isBusyIo = true; ioCancelled = false; updateActionButtons()
        setProgress(5, message: "正在向 Photoshop 请求读取当前文档图层…")
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let dir = self.startJob(prepared: nil)
                let res = try await self.ps.runAction(
                    jobDir: dir, action: photo ? "photo-read" : "read",
                    isCancelled: { self.ioCancelFlag.value },
                    onStatus: { self.setProgress(self.progressBar.doubleValue, message: $0) },
                    onProgress: { pct in
                        self.setProgress(Double(pct) * 0.2, message: photo ? "正在读取照片图层…" : pct <= 50 ? "正在读取 Photoshop 输入图层…" : "正在读取去星背景…")
                    }
                )
                self.window?.makeKeyAndOrderFront(nil)
                let src = SourceInfo()
                src.fromPhotoshop = true
                src.dpi = (res["dpi"] as? NSNumber)?.doubleValue ?? 300
                src.docId = (res["docId"] as? NSNumber)?.intValue ?? 0
                src.docName = res["name"] as? String ?? "Photoshop"
                src.width = (res["w"] as? NSNumber)?.intValue ?? 0
                src.height = (res["h"] as? NSNumber)?.intValue ?? 0
                src.depth = (res["depth"] as? NSNumber)?.intValue ?? 16
                src.profile = res["profile"] as? String ?? "sRGB IEC61966-2.1"
                src.mode = res["mode"] as? String ?? "pair"
                src.screen = (res["screen"] as? NSNumber)?.boolValue ?? false
                src.inputName = res["input"] as? String ?? ""
                src.backgroundName = res["background"] as? String ?? ""
                let iccURL = dir.appendingPathComponent("icc.bin")
                if (res["linked"] as? NSNumber)?.boolValue == true {
                    src.iccBytes = try? Data(contentsOf: iccURL)
                } else {
                    src.iccBytes = ColorManager.findProfile(named: src.profile)
                    if let icc = src.iccBytes { try? icc.write(to: iccURL, options: .atomic) }
                }
                self.source = src
                self.isBusyIo = false
                self.startWorkerAndInitialRender()
            } catch is CancellationError {
                self.setProgress(0, message: "读取已取消。")
                self.isBusyIo = false; self.updateActionButtons()
            } catch {
                self.setProgress(0, message: "读取失败：\(error.localizedDescription)")
                self.isBusyIo = false; self.updateActionButtons()
                self.showNotice(title: "从 Photoshop 读取失败", message: error.localizedDescription)
            }
        }
    }

    func beginLoadTiffPair(firstPath: String, bgPath: String, firstIsStars: Bool, screenMode: Bool, photo: Bool = false) {
        guard !isBusyIo && !isRendering else { return }
        isBusyIo = true; ioCancelled = false; updateActionButtons()
        setProgress(5, message: "读取输入 TIFF 文件…")
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let dir = self.startJob(prepared: nil)
                let info = try await Task.detached {
                    try TiffIO.loadTiffPairToJob(
                        firstPath: firstPath, bgPath: bgPath, photo: photo,
                        firstIsStars: firstIsStars, screenMode: screenMode,
                        jobDir: dir, isCancelled: { self.ioCancelFlag.value },
                        progress: { pct, msg in
                            DispatchQueue.main.async { self.setProgress(Double(pct) * 0.2, message: msg) }
                        }
                    )
                }.value
                if self.ioCancelled { throw CancellationError() }
                self.source = info
                self.isBusyIo = false
                self.startWorkerAndInitialRender()
            } catch is CancellationError {
                self.setProgress(0, message: "打开 TIFF 已取消。")
                self.isBusyIo = false; self.updateActionButtons()
            } catch {
                self.setProgress(0, message: "载入 TIFF 失败：\(error.localizedDescription)")
                self.isBusyIo = false; self.updateActionButtons()
                self.showNotice(title: "打开 TIFF 失败", message: error.localizedDescription)
            }
        }
    }

    func beginExportTiff() {
        guard canExport, let src = source, let dir = jobDir else { return }
        let panel = NSSavePanel()
        panel.title = "导出 16 位合成 TIFF"
        panel.allowedContentTypes = allowedTypes(["tif", "tiff"])
        panel.nameFieldStringValue = "\(src.docName.isEmpty ? "MingStarSoft" : src.docName)_Desktop.tif"
        guard panel.runModal() == .OK, let target = panel.url, canExport else { return }

        isBusyIo = true; ioCancelled = false; updateActionButtons()
        setProgress(20, message: "正在导出 16 位像素…")
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                try ProjectIO.guardOutput(target: target, source: src)
                guard let icc = src.iccBytes else {
                    throw StarSoftError("找不到源 ICC 配置。请用新建 PS 文档，在 Photoshop 内嵌入原配置后导出。")
                }
                try await self.prepareOutput(kind: "tiff", update: false)
                let u16 = dir.appendingPathComponent("composite.u16")
                self.setProgress(65, message: "正在写入 16 位无压缩 TIFF…")
                try await Task.detached {
                    try TiffIO.writeChecked(u16URL: u16, outTiffURL: target, width: src.width, height: src.height, dpi: src.dpi, iccBytes: icc, isCancelled: { self.ioCancelFlag.value })
                }.value
                try? FileManager.default.removeItem(at: u16)
                self.setProgress(100, message: "已导出 16 位 TIFF：\(target.path)")
                self.showNotice(title: "MingStarSoft Desktop", message: "导出成功：\n\(target.path)")
            } catch is CancellationError {
                self.setProgress(0, message: "已取消导出。")
            } catch {
                self.setProgress(0, message: "导出失败：\(error.localizedDescription)")
                self.showNotice(title: "导出 TIFF 失败", message: error.localizedDescription)
            }
            self.isBusyIo = false; self.updateActionButtons()
        }
    }

    // MARK: - Render Pipeline

    func startWorkerAndInitialRender() {
        guard let dir = jobDir, let src = source else { return }
        viewport.beforeImage = nil; viewport.afterImage = nil
        viewport.sourceWidth = src.width; viewport.sourceHeight = src.height
        brightStars = []; starIdx = -1; lblStarNav.stringValue = "0/0"
        updateSourceBadge()
        maskView = 0
        setSourceMode()
        do {
            try worker.start(jobDir: dir)
            initialLoad = true
            triggerRender(fitAfter: true)
        } catch {
            setProgress(0, message: "启动计算进程失败：\(error.localizedDescription)")
            showNotice(title: "MingStarSoft 启动失败", message: error.localizedDescription)
        }
    }

    func parametersChanged() {
        if !suppressSlider { propagateGroup() }
        guard source != nil && !isBusyIo else { return }
        historyIndex = -1; ready = false; revision += 1
        if viewport.localRange { updateRangeGesture() }
        else if !rangeAdjusting { viewport.rangeGuide = nil; viewport.rangeSettling = false }
        if let owner = dragOwnerId {
            dragNeedsRender = true
            if isMaskAdjustment(owner) { requestLiveMask() }
            else if !maskIsVisible {
                if viewport.viewMode == 1 { setViewMode(0) }
                requestSoftPreview()
            }
            return
        }
        setProgress(0, message: "等待更新预览…")
        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self] _ in
            self?.triggerRender(fitAfter: false)
        }
        updateActionButtons()
    }

    func triggerRender(fitAfter: Bool = false) {
        guard let src = source, let dir = jobDir else { return }
        if viewport.draggingUPoint { resumeMaskRender = true; return }
        if dragOwnerId != nil { dragNeedsRender = true; return }
        if isRendering { renderQueued = true; return }

        setProgress(fitAfter ? 20 : 0, message: fitAfter ? "即将生成全尺寸预览…" : "正在更新预览…")
        endNative(restore: false); endSoftPreview(keepUntilFrame: awaitDragResult)
        isRendering = true; ready = false; renderQueued = false
        let myRev = revision
        let snap = params.clone()
        let cmd: [String: Any] = [
            "cmd": "render", "restore": fitAfter,
            "settings": snap.toWorkerSettings(
                historyIndex: historyIndex, restoreEntry: restoreFromEntry,
                displayFrame: displayFrame, useGpu: chkUseGpu.isChecked, maskView: maskView
            )
        ]
        updateActionButtons()

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer {
                self.isRendering = false
                self.initialLoad = false
                self.resumeMaskPreview()
                if self.softDragActive { self.requestSoftPreview() }
                self.updateActionButtons()
                if self.renderQueued {
                    self.renderQueued = false
                    self.triggerRender(fitAfter: false)
                }
            }
            do {
                let reply = try await self.worker.send(cmd)
                guard myRev == self.revision else { return }
                let div = (reply["divisor"] as? NSNumber)?.intValue ?? 1
                self.divisor = div
                self.viewport.divisor = div
                let w = (src.width + div - 1) / div
                let h = (src.height + div - 1) / div

                if self.viewport.beforeImage == nil {
                    let bImg = try await Task.detached {
                        try ColorManager.displayCGImage(dir: dir, filename: "before.rgb", source: src, width: w, height: h)
                    }.value
                    guard myRev == self.revision else { return }
                    self.viewport.beforeImage = bImg
                }

                let boostVer = (reply["preBoostVersion"] as? NSNumber)?.intValue ?? 0
                var preB = (boostVer == 0) ? nil : self.viewport.preBoostImage
                if boostVer != 0 && (boostVer != self.preBoostVersion || preB == nil) {
                    preB = try await Task.detached {
                        try ColorManager.displayCGImage(dir: dir, filename: "preBoost.rgb", source: src, width: w, height: h)
                    }.value
                    guard myRev == self.revision else { return }
                }

                let softVer = (reply["preSoftVersion"] as? NSNumber)?.intValue ?? 0
                var preS = (softVer == 0) ? nil : self.viewport.preSoftImage
                if softVer != 0 && (softVer != self.preSoftVersion || preS == nil) {
                    preS = try await Task.detached {
                        try ColorManager.displayCGImage(dir: dir, filename: "preSoft.rgb", source: src, width: w, height: h)
                    }.value
                    guard myRev == self.revision else { return }
                }

                // A selection-only edit has no pixels to reload.
                let patch = reply["patch"] as? [String: Any]
                let afterImg: CGImage
                if let old = self.viewport.afterImage, old.width == w, old.height == h,
                   patch?["parent"] as? Int == self.displayFrame, patch?["w"] as? Int == 0 {
                    afterImg = old
                } else {
                    afterImg = try await Task.detached {
                        try ColorManager.displayCGImage(dir: dir, filename: "after.rgb", source: src, width: w, height: h)
                    }.value
                }
                guard myRev == self.revision else { return }

                let accepted = try await self.worker.send(["cmd": "accept"])
                guard myRev == self.revision else { return }
                let history = try await Task.detached { try HistoryList.load(dir: dir) }.value
                guard myRev == self.revision else { return }

                self.preBoostVersion = boostVer; self.viewport.preBoostImage = preB
                self.preSoftVersion = softVer; self.viewport.preSoftImage = preS
                self.viewport.afterImage = afterImg
                self.displayFrame = (reply["frame"] as? NSNumber)?.intValue ?? (self.displayFrame + 1)
                self.softPreview = false
                self.viewport.showLiveCurveOrSoft = false

                let applied = history.entries[history.active].settings
                self.renderStep = applied.manual ? applied.step : 3
                self.softStage = (self.renderStep == 3)
                self.awaitDragResult = false

                self.setDeviceStatus(reply["gpu"] as? String ?? "", reply["gpuError"] as? String ?? "")
                self.readMaskSettings(reply)
                self.readLocalMaskCounts(reply)
                self.readPicker(dir: dir)
                self.maskFrameAccepted()
                self.refreshHistory(history)
                self.readRange(reply, dir: dir, live: false)

                if fitAfter { self.viewport.fitViewport() }
                self.updateImageVisibility()

                self.brightStars = []
                if let pts = reply["points"] as? [[Any]] {
                    for pair in pts where pair.count >= 2 {
                        let px = ((pair[0] as? NSNumber)?.doubleValue ?? 0)
                        let py = ((pair[1] as? NSNumber)?.doubleValue ?? 0)
                        self.brightStars.append(NSPoint(x: (px + 0.5) / Double(div) - 0.5, y: (py + 0.5) / Double(div) - 0.5))
                    }
                }
                self.lblStarNav.stringValue = self.brightStars.isEmpty ? "0/0" : "\((self.starIdx >= 0 && self.starIdx < self.brightStars.count) ? (self.starIdx + 1) : 1)/\(self.brightStars.count)"

                let refs = (reply["refs"] as? NSNumber)?.intValue ?? 0
                let boostCnt = (reply["boost"] as? NSNumber)?.intValue ?? 0
                let softCnt = (reply["soft"] as? NSNumber)?.intValue ?? 0
                let cacheS = reply["cache"] as? String ?? ""
                let scanS = reply["scan"] as? String ?? ""
                self.lblCacheInfo.stringValue = self.photoMode ? "通用柔焦 · \(softCnt) 个滤镜 · CPU 16 位" : "参考星 \(refs) · 强化 \(boostCnt) · 柔焦 \(softCnt) · 缓存 \(cacheS)/\(scanS)"

                let stream = (reply["stream"] as? NSNumber)?.boolValue ?? false
                let persistent = (accepted["persistent"] as? NSNumber)?.boolValue ?? true
                var st = div > 1 ? "1/\(div) 近似预览 · 原尺寸输出" : (stream ? "分块模式 · 原尺寸" : "就绪")
                if !persistent { st += " · 请手动保存工程" }
                else if src.projectPath != nil { st += " · 如有修改请保存工程" }
                self.ready = true
                self.setProgress(100, message: st)
            } catch is CancellationError {
                // ignore
            } catch {
                if myRev == self.revision {
                    self.awaitDragResult = false
                    self.endSoftPreview()
                    self.updateImageVisibility()
                    self.setProgress(0, message: "计算失败：\(error.localizedDescription)")
                    self.showNotice(title: "MingStarSoft 计算错误", message: error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Controls Synchronization

    func beginAdjustment(_ owner: String) {
        guard dragOwnerId == nil && !initialLoad && !isBusyIo && viewport.beforeImage != nil && viewport.afterImage != nil else { return }
        endNative(restore: false)
        dragOwnerId = owner
        beginRangeGesture()
        let isShrink = (owner == "q.shrink" || (params.manual && params.step == 1))
        let isBoost = (owner == "q.boost" || (params.manual && params.step == 2))
        if isShrink { dragStage = 0 }
        else if isBoost { dragStage = viewport.preBoostImage != nil ? 1 : 0 }
        else { dragStage = softStage ? 2 : (viewport.preBoostImage != nil ? 1 : 0) }
        if isMaskAdjustment(owner) { requestLiveMask() }
        dragNeedsRender = (debounceTimer?.isValid == true) || renderQueued || isRendering
        if isRendering { revision += 1 }
        debounceTimer?.invalidate(); debounceTimer = nil
        renderQueued = false
        updateImageVisibility()
        updateActionButtons()
    }

    func endAdjustment(_ owner: String) {
        guard dragOwnerId == owner else { return }
        endSoftPreview(keepUntilFrame: dragNeedsRender)
        viewport.fadeRange()
        dragOwnerId = nil
        let changed = dragNeedsRender
        endRangeGesture(changed: changed)
        dragNeedsRender = false
        endMaskGesture(keepUntilFrame: changed)
        if changed {
            awaitDragResult = true
            if viewport.viewMode == 1 { setViewMode(0) }
            triggerRender(fitAfter: false)
        }
        updateImageVisibility()
        updateActionButtons()
    }

    func applyPreset(sh: Int, bo: Int, so: Int, rg: Int, sa: Int, follow: Bool = false, historyIndex idx: Int = -1, render: Bool = true) {
        debounceTimer?.invalidate(); debounceTimer = nil
        if idx < 0 && !applyingSnapshot { params.quickLimit = 0 }
        suppressSlider = true
        slShrink.intValue = sh; params.shrink = sh
        slBoost.intValue = bo; params.boost = bo
        slSoft.intValue = so; params.soft = so
        slCoreStrength.intValue = params.coreStrength
        slCoreBlend.intValue = params.coreBlend
        slMidResponse.intValue = params.midResponse
        slRange.intValue = rg; params.range = rg
        slSat.intValue = sa; params.sat = sa
        swQuickGraded.setOn(params.graded)
        swQuickRescue.setOn(params.rescue)
        swQuickFollow.setOn(follow); params.follow = follow
        suppressSlider = false
        historyIndex = idx
        restoreFromEntry = applyingSnapshot && idx >= 0
        updateQuickUiVisuals()
        updateCollapsibleSummaries()
        if render && source != nil && !isBusyIo {
            revision += 1; ready = false
            triggerRender(fitAfter: false)
        }
    }

    func fromQuick() -> [String: Int] {
        var d = spec.controls.mapValues { $0[2] }
        d["inner"] = params.shrink; d["outer"] = params.shrink
        d["graded"] = params.graded ? 1 : 0
        d["rescue"] = params.rescue ? 65 : 0
        d["limit"] = params.quickLimit
        for step in 2...3 { d.merge(StarRange.defaults(step)) { _, new in new } }
        d["opacity"] = params.boost
        d["coreStyle"] = params.coreStyle
        let styleName = params.coreStyle == 1 ? "full" : "tight"
        if let cs = spec.coreStyles?[styleName] {
            d["layers"] = Int((cs["layers"] ?? 3).rounded())
            d["core"] = Int(((cs["core"] ?? 0) * 100.0).rounded())
            d["keep"] = Int(((cs["keep"] ?? 0.6) * 100.0).rounded())
        }
        let gf = computeGuidedFilter(params.soft)
        d["model"] = 2; d["amount"] = gf[0]; d["size"] = max(55, params.range); d["swell"] = gf[2]
        d["coreStrength"] = params.coreStrength; d["coreBlend"] = params.coreBlend; d["midResponse"] = params.midResponse; d["sat"] = params.sat
        d["follow"] = params.follow ? 1 : 0
        d["threshold"] = d["follow"] == 1 ? 36 : 19
        return d
    }

    func computeGuidedFilter(_ softPct: Int) -> [Int] {
        let s = max(0.0, min(100.0, Double(softPct))) / 100.0
        let maxAmt = spec.grades[3][0]
        let amt = s * Double(maxAmt)
        var i = 0
        while i < 3 && amt > Double(spec.grades[i][0]) { i += 1 }
        let aAmt = i == 0 ? 0 : spec.grades[i - 1][0]
        let aSize = i == 0 ? 80 : spec.grades[i - 1][1]
        let aSwell = i == 0 ? 50 : spec.grades[i - 1][2]
        let bAmt = spec.grades[i][0], bSize = spec.grades[i][1], bSwell = spec.grades[i][2]
        let u = bAmt > aAmt ? (amt - Double(aAmt)) / Double(bAmt - aAmt) : 0.0
        return [Int(amt.rounded()), Int((Double(aSize) + u * Double(bSize - aSize)).rounded()), Int((Double(aSwell) + u * Double(bSwell - aSwell)).rounded())]
    }

    func switchMode(manual: Bool) {
        guard !photoMode, params.manual != manual else { return }
        if manual && params.detail == nil { params.detail = fromQuick() }
        closeMaskPreview()
        params.manual = manual; maskView = 0
        refreshControls()
        inspectorScroll.contentView.scroll(to: .zero)
        parametersChanged()
    }

    func goToStep(_ step: Int) {
        guard !photoMode, params.step != step || maskView != 0 else { return }
        closeMaskPreview()
        params.step = step; maskView = 0; uPointAddKind = nil; showStarHits = false; uPointCounts.removeAll()
        refreshControls()
        inspectorScroll.contentView.scroll(to: .zero)
        parametersChanged()
    }

    func setGrade(_ idx: Int, fromQuick: Bool) {
        if fromQuick && params.detail == nil { params.detail = self.fromQuick() }
        guard idx >= 0 && idx < spec.grades.count else { return }
        let g = spec.grades[idx]
        params.detail?["model"] = 2; params.detail?["amount"] = g[0]; params.detail?["size"] = g[1]; params.detail?["swell"] = g[2]
        params.manual = true; params.step = 3; maskView = 0
        refreshControls()
        inspectorScroll.contentView.scroll(to: .zero)
        parametersChanged()
    }

    func applyManualCoreStyle(_ idx: Int) {
        params.detail?["coreStyle"] = idx
        let styleName = idx == 1 ? "full" : "tight"
        if let cs = spec.coreStyles?[styleName] {
            params.detail?["layers"] = Int((cs["layers"] ?? 3).rounded())
            params.detail?["core"] = Int(((cs["core"] ?? 0) * 100.0).rounded())
            params.detail?["keep"] = Int(((cs["keep"] ?? 0.6) * 100.0).rounded())
        } else {
            params.detail?["layers"] = idx == 1 ? 5 : 3
            params.detail?["core"] = idx == 1 ? 115 : 0
            params.detail?["keep"] = idx == 1 ? 55 : 60
        }
        refreshControls()
        parametersChanged()
    }

    func resetManual(all: Bool) {
        closeMaskPreview()
        if all {
            params.opticalKnee = true
            params.filters.removeAll()
            params.detail = fromQuick()
            params.inCurve = nil; params.outCurve = nil
            params.localMasks = nil; params.boostMasks = nil; params.zoneMasks = nil
            uPointActiveId = nil; uPointAddKind = nil; uPointCounts.removeAll()
        } else {
            params.current(params.step)?.legacy = false
            for (k, st) in belongs where (photoMode ? k.hasPrefix("pf") : st == params.step) {
                if let def = spec.controls[k]?[2] { params.detail?[k] = def }
            }
            if params.step == 1 { params.inCurve = nil; params.outCurve = nil; params.zoneMasks = nil }
            if params.step > 1 { params.detail?.merge(StarRange.defaults(params.step)) { _, new in new } }
            if params.step == 2 { params.boostMasks = nil }
            if params.step == 3 { params.localMasks = nil; uPointActiveId = nil; uPointAddKind = nil; uPointCounts.removeAll() }
        }
        maskView = 0
        refreshControls()
        parametersChanged()
        inspectorScroll.contentView.scroll(to: .zero)
    }

    func inspectMask(_ view: Int) {
        closeMaskPreview()
        maskView = view
        if view != 0 { setViewMode(0) }
        refreshControls()
        parametersChanged()
    }

    func showGrade() {
        guard let d = params.detail else { return }
        let idx = spec.grades.firstIndex(where: { d["amount"] == $0[0] && d["size"] == $0[1] && d["swell"] == $0[2] }) ?? -1
        gradeSeg.setSelectedIndex(idx, silent: true)
        if params.manual { quickGradeSeg.setSelectedIndex(idx, silent: true) }
    }

    func updateQuickFilterCoreLocks() {
        let locked = (params.soft == 0)
        slCoreStrength.isEnabled = !locked
        slCoreBlend.isEnabled = !(locked || params.coreStrength == 0)
        slMidResponse.isEnabled = !locked
    }

    func updateManualFilterCoreLocks() {
        guard let d = params.detail else { return }
        let locked = (d["model"] == 2 && d["swell"] == 0)
        knobs["coreStrength"]?.isEnabled = !locked
        knobs["coreBlend"]?.isEnabled = !(locked || (d["coreStrength"] ?? 100) == 0)
    }

    func updateQuickUiVisuals() {
        quickCoreSeg.setSelectedIndex(params.coreStyle, silent: true)
        updateQuickFilterCoreLocks()
        if !params.manual {
            let gf = computeGuidedFilter(params.soft)
            let idx = spec.grades.firstIndex(where: { $0[0] == gf[0] && $0[1] == params.range && $0[2] == gf[2] }) ?? -1
            quickGradeSeg.setSelectedIndex(idx, silent: true)
        }
        var active = -1
        if !params.follow {
            if params.shrink == 0 && params.boost == 0 && params.soft == 0 { active = 0 }
            else if params.shrink == 35 && params.boost == 35 && params.soft == 35 { active = 1 }
            else if params.shrink == 50 && params.boost == 50 && params.soft == 50 { active = 2 }
            else if params.shrink == 65 && params.boost == 75 && params.soft == 80 { active = 3 }
        } else if params.shrink == 75 && params.boost == 65 && params.soft == 50 { active = 4 }
        for (i, b) in quickPresetButtons.enumerated() { b.isActive = (i == active) }
    }

    func updateCollapsibleSummaries() {
        quickKnobsCard.setSummary("\(params.shrink)% · \(params.boost)% · \(params.soft)%" + (params.quickLimit == 150 ? " · 旧版 150 颗" : ""))
        if let d = params.detail {
            func summary(_ region: Int) -> String {
                switch curveMode(region) {
                case 1: return "曲线"
                case 2: return "旧叠加"
                default: return "\(d[region == 0 ? "inner" : "outer"] ?? 50)%"
                }
            }
            step1Card.setSummary("内 \(summary(0)) · 外 \(summary(1))")
            step2Card.setSummary("\(d["layers"] ?? 3)层 · \(d["opacity"] ?? 50)%")
            step3Card.setSummary("\(d["amount"] ?? 240)% · 核\(d["coreStrength"] ?? 100)%/\(d["coreBlend"] ?? 60)%")
        }
    }

    func refreshControls() {
        let manual = params.manual
        let step = params.step
        modeSeg.setSelectedIndex(manual ? 1 : 0, silent: true)
        stepSeg.setSelectedIndex(step - 1, silent: true)
        quickPane.isHidden = manual
        manualPane.isHidden = !manual
        updateCollapsibleSummaries()

        if !manual {
            updateQuickUiVisuals()
            uPointAddKind = nil
            updateUPointReadout()
            syncViewportState()
            return
        }

        if params.detail == nil { params.detail = fromQuick() }
        if let sky = params.detail?["sky"], sky != 3, let presets = maskPresets, sky >= 0, sky < presets.count {
            for (i, k) in Self.levelKeys.enumerated() { params.detail?[k] = presets[sky][i] }
            params.detail?["skyBase"] = sky
        }
        guard let d = params.detail else { return }

        showPhotoPanel(d)
        zoneViewSeg.isHidden = photoMode || (step != 1)
        zoneViewSeg.setSelectedIndex(maskView, silent: true)
        boostViewSeg.setSelectedIndex(maskView == 3 ? 1 : 0, silent: true)
        if d["sky"] == 3 { levelsAdvSection.isExpanded = true }

        sections["magnitude"]?.isHidden = (d["profile"] == 3)
        knobs["colorBlend"]?.isEnabled = (d["rescue"] ?? 0) > 0
        sections["balance"]?.isHidden = (d["profile"] != 0)
        sections["auto"]?.isHidden = (d["blackMask"] != 0)
        let model = d["model"] ?? 2
        legacyOptics.isHidden = model == 2
        legacyOptics.stringValue = model == 2 ? "" : legacyOpticsName(model)
        sections["filterGrades"]?.isHidden = (model != 2)
        sections["filter"]?.isHidden = (model != 2)
        sections["psf"]?.isHidden = (d["model"] != 1)
        sections["far"]?.isHidden = (d["model"] != 0)
        sections["transition"]?.isHidden = (d["follow"] != 1 || StarRange.active(d, 3))
        for panel in rangePanels.values { panel.refresh(d) }

        suppressSlider = true
        if let coreRow = knobs["core"] {
            let maxCore = (d["coreStyle"] == 1) ? 200.0 : 100.0
            coreRow.slider.maxValue = maxCore
            if (d["core"] ?? 0) > Int(maxCore) { params.detail?["core"] = Int(maxCore) }
        }
        for (k, row) in knobs {
            if let v = params.detail?[k] { row.intValue = v }
        }
        for (k, seg) in choices {
            if let v = params.detail?[k] { seg.setSelectedIndex(v, silent: true) }
        }
        for (k, sw) in checks {
            if let v = params.detail?[k] { sw.setOn(v != 0) }
        }
        updateManualFilterCoreLocks()
        showGrade()
        syncCurvePlot()
        suppressSlider = false

        refreshUPointPanel()
        updateUPointReadout()
        syncViewportState()
    }

    func restoreAdjustment(_ p: RenderParams, index: Int, render: Bool) {
        if render { closeMaskPreview(); maskView = 0 }
        params.filters = p.filters.map { $0.copy() }
        for row in params.filters where row.step > 1 {
            for key in StarRange.defaults(row.step).keys where row.detail[key] == nil {
                row.detail[key] = spec.controls[key]?[2]
            }
        }
        params.photo = photoMode; params.manual = p.manual; params.step = p.step
        params.graded = p.graded; params.rescue = p.rescue
        params.quickLimit = p.quickLimit
        params.coreStyle = p.coreStyle; params.coreStrength = p.coreStrength; params.coreBlend = p.coreBlend; params.midResponse = p.midResponse; params.opticalKnee = p.opticalKnee
        if var det = p.detail {
            for (k, arr) in spec.controls where det[k] == nil { det[k] = arr[2] }
            params.detail = det
        } else {
            params.detail = nil
        }
        params.inCurve = p.inCurve; params.outCurve = p.outCurve
        params.localMasks = p.localMasks?.map { $0.clone() }
        params.boostMasks = p.boostMasks?.map { $0.clone() }
        params.zoneMasks = p.zoneMasks?.map { $0.clone() }
        if let list = activeMasks, !list.isEmpty {
            if uPointActiveId == nil || !list.contains(where: { $0.id == uPointActiveId }) {
                uPointActiveId = list[0].id
            }
        } else {
            uPointActiveId = nil
        }
        refreshControls()
        applyingSnapshot = true
        applyPreset(sh: p.shrink, bo: p.boost, so: p.soft, rg: p.range, sa: p.sat, follow: p.follow, historyIndex: index, render: render)
        applyingSnapshot = false
        if render {
            inspectorScroll.contentView.scroll(to: .zero)
            setViewMode(0)
        }
    }

    // MARK: - Region editing. Curve drags share the viewport's draft queue.
    func curveMode(_ region: Int) -> Int {
        let key = region == 0 ? "inCurveMode" : "outCurveMode"
        return params.detail?[key] ?? ((region == 0 ? params.inCurve : params.outCurve) == nil ? 0 : 2)
    }

    func setUserCurve(_ region: Int, _ pts: [[Int]]?) {
        if region == 0 { params.inCurve = pts } else { params.outCurve = pts }
        params.detail?[region == 0 ? "inCurveMode" : "outCurveMode"] = 1
    }

    func syncCurvePlot() {
        let mode = curveMode(curveRegion)
        curveRegionsSeg.setSelectedIndex(curveRegion, silent: true)
        curveModesSeg.setSelectedIndex(mode == 2 ? -1 : mode, silent: true)
        curveModeNotice.isHidden = mode != 2
        sections["innerSlider"]?.isHidden = curveRegion != 0 || mode != 0
        sections["outerSlider"]?.isHidden = curveRegion != 1 || mode != 0
        knobs["inner"]?.isEnabled = curveMode(0) == 0
        knobs["outer"]?.isEnabled = curveMode(1) == 0
        sections["customCurve"]?.isHidden = mode != 1
        sections["magGroup"]?.isHidden = mode == 1
        sections["curveMagGroup"]?.isHidden = mode != 1
        sections["magLevels"]?.isHidden = params.detail?["graded"] != 1
        sections["curveMagLevels"]?.isHidden = params.detail?["curveGraded"] != 1
        curvePlot.userPoints = (curveRegion == 0) ? params.inCurve : params.outCurve
        curvePlot.updateReading()
    }

    // MARK: - History & Navigation

    func refreshHistory(_ h: HistoryList) {
        if historyEntries.count != h.entries.count || (historyEntries.last?.at != h.entries.last?.at) {
            if h.active > 0, let p = h.entries[h.active].parent {
                redoBranch[p] = h.active
            }
            historyEntries = h.entries
        }
        historyIndex = h.active
        historyCard.setCount(h.entries.count)
        rebuildHistoryRows()
        restoreAdjustment(h.entries[h.active].settings, index: h.active, render: false)
    }

    func rebuildHistoryRows() {
        for v in historyListStack.arrangedSubviews { historyListStack.removeArrangedSubview(v); v.removeFromSuperview() }
        historyEmptyLabel.isHidden = !historyEntries.isEmpty
        historyScroll.isHidden = historyEntries.isEmpty
        for (idx, entry) in historyEntries.enumerated() {
            let selected = (idx == historyIndex)
            let row = DarkCardView(bg: selected ? Theme.mintBg : .clear, border: .clear, radius: 9)
            row.translatesAutoresizingMaskIntoConstraints = false
            let st = makeVStack(spacing: 3, alignment: .leading)
            let top = makeHStack(spacing: 6, alignment: .centerY)
            let stageLbl = makeLabel(entry.stageLabel, size: 12, weight: .semibold, color: selected ? Theme.mintText : Theme.porcelain)
            let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let timeLbl = makeLabel(entry.timeLabel, size: 10.5, color: Theme.muted, mono: true)
            top.addArrangedSubview(stageLbl); top.addArrangedSubview(sp); top.addArrangedSubview(timeLbl)
            let valLbl = makeLabel(entry.valuesLabel, size: 11, color: Theme.muted)
            st.addArrangedSubview(top); st.addArrangedSubview(valLbl)
            row.addSubview(st)
            NSLayoutConstraint.activate([
                st.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
                st.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -6),
                st.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
                st.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
                top.widthAnchor.constraint(equalTo: st.widthAnchor),
                valLbl.widthAnchor.constraint(equalTo: st.widthAnchor)
            ])
            let tap = HistoryRowGesture(index: idx, target: self, action: #selector(onClickHistoryRow(_:)))
            row.addGestureRecognizer(tap)
            historyListStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: historyListStack.widthAnchor).isActive = true
        }
    }

    @objc private func onClickHistoryRow(_ sender: HistoryRowGesture) {
        guard !suppressSlider && !isBusyIo && !isRendering && sender.index >= 0 && sender.index < historyEntries.count else { return }
        restoreAdjustment(historyEntries[sender.index].settings, index: sender.index, render: true)
    }

    func historyTarget(redo: Bool) -> Int {
        guard historyIndex >= 0 && historyIndex < historyEntries.count else { return -1 }
        let active = historyIndex
        let current = historyEntries[active]
        if !redo {
            let prev = current.parent ?? (active - 1)
            return (prev >= 0 && prev < active) ? prev : -1
        }
        if let next = redoBranch[active], next > active, next < historyEntries.count,
           (historyEntries[next].parent ?? (next - 1)) == active { return next }
        for i in stride(from: historyEntries.count - 1, through: active + 1, by: -1) {
            if (historyEntries[i].parent ?? (i - 1)) == active { return i }
        }
        return -1
    }

    func browseHistory(redo: Bool) {
        guard !isRendering && !liveInFlight && dragOwnerId == nil && !viewport.draggingUPoint && !isBusyIo && historyIndex >= 0 else { return }
        let current = historyIndex
        let next = (!redo && debounceTimer?.isValid == true) ? current : historyTarget(redo: redo)
        guard next >= 0 && next < historyEntries.count else { return }
        if next < current { redoBranch[next] = current }
        debounceTimer?.invalidate(); debounceTimer = nil
        restoreAdjustment(historyEntries[next].settings, index: next, render: true)
    }

    func setViewMode(_ mode: Int) {
        if mode != 0 { closeMaskPreview() }
        endNative(restore: false)
        viewport.viewMode = mode
        viewModeSeg.setSelectedIndex(mode == 1 ? 0 : (mode == 0 ? 1 : 2), silent: true)
        updateImageVisibility()
    }

    func jumpBrightStar(_ delta: Int) {
        guard !brightStars.isEmpty && viewport.afterImage != nil else { return }
        endNative(restore: false)
        if starIdx < 0 { starIdx = delta > 0 ? 0 : brightStars.count - 1 }
        else { starIdx = (starIdx + delta + brightStars.count) % brightStars.count }
        viewport.centerOnPreviewPoint(brightStars[starIdx])
        lblStarNav.stringValue = "\(starIdx + 1)/\(brightStars.count)"
    }

    // MARK: - Status & Visibility Sync

    func setProgress(_ value: Double, message: String) {
        let clamped = max(0, min(100, value))
        progressBar.doubleValue = clamped
        loadingProgress.doubleValue = clamped
        lblPercent.stringValue = "\(Int(round(clamped)))%"
        loadingPctLabel.stringValue = "\(Int(round(clamped)))%"
        lblStatus.stringValue = message
        loadingMsgLabel.stringValue = message
        syncStatusIndicator()
    }

    func syncStatusIndicator() {
        let msg = lblStatus.stringValue
        if msg.contains("失败") || msg.contains("错误") { statusDot.state = .failed }
        else if isBusyIo || isRendering { statusDot.state = .running }
        else { statusDot.state = .done }
    }

    func setDeviceStatus(_ device: String, _ error: String) {
        let dev = device.trimmingCharacters(in: .whitespacesAndNewlines)
        if !chkUseGpu.isChecked {
            chkUseGpu.title = "CPU · 加速已关闭"
            chkUseGpu.toolTip = "勾选后启用 macOS 原生多核 FP64 加速。"
        } else if !dev.isEmpty {
            chkUseGpu.title = "多核 · \(dev)"
            chkUseGpu.toolTip = "\(dev)\n加速缩星曲线、星核强化、柔焦镜绘制与分层合成。"
        } else if !error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            chkUseGpu.title = "CPU · 加速不可用"
            chkUseGpu.toolTip = error
        } else {
            chkUseGpu.title = "使用原生多核加速"
            chkUseGpu.toolTip = "预览完成后显示实际参与计算的加速设备。"
        }
    }

    func updateSourceBadge() {
        guard let src = source else { lblDocBadge.stringValue = "未载入图像"; lblDocBadge.toolTip = nil; return }
        lblDocBadge.stringValue = "\(src.docName) · \(src.depth)-bit · \(src.width)×\(src.height)"
        let origin = src.fromPhotoshop ? "Photoshop · \(src.docName)" : (src.projectPath == nil ? (photoMode ? "单张照片" : "本地双 TIFF") : "工程 · \(src.docName)")
        var tip = "来源：\(origin)\n尺寸：\(src.width) × \(src.height)（\(src.depth) 位）\n色彩：\(src.profile)\n输入：\(src.inputName) + \(src.backgroundName)"
        if src.assumedSrgb || src.iccBytes == nil { tip += "\n未找到嵌入配置，预览按 sRGB 显示。" }
        lblDocBadge.toolTip = tip
    }

    func updateImageVisibility() {
        let stage = activeCompareStage
        if comparing {
            viewModeSeg.setSelectedIndex(stage == 0 ? 0 : -1, silent: true)
        } else {
            viewModeSeg.setSelectedIndex(viewport.viewMode == 1 ? 0 : (viewport.viewMode == 0 ? 1 : 2), silent: true)
        }
        dragHintLabel.stringValue = dragOwnerId != nil || viewport.draggingUPoint ? "实时预览  ·  松开精算" : stage == 2 ? "柔焦前  ·  松开查看效果" : (stage == 1 ? "强化前  ·  松开查看效果" : "原图  ·  松开查看效果")
        if let hint = rangeDragHint { dragHintLabel.stringValue = hint }
        dragHintChip.isHidden = !(!maskIsVisible && !isBusyIo && (dragOwnerId != nil || viewport.draggingPan || viewport.draggingUPoint))
        syncViewportState()
        refreshViewportTools()
    }

    func updateActionButtons() {
        let busy = isBusyIo || isRendering || dragOwnerId != nil || liveInFlight || viewport.draggingUPoint
        let waiting = isBusyIo || initialLoad
        btnUndo.isEnabled = !busy && source != nil && (historyTarget(redo: false) >= 0 || debounceTimer?.isValid == true)
        btnRedo.isEnabled = !busy && source != nil && historyTarget(redo: true) >= 0
        btnLabLaunch.isEnabled = !busy
        btnLabStart.isEnabled = !busy
        btnPhotoStart.isEnabled = !busy
        chkUseGpu.isEnabled = !busy
        modeSeg.isEnabled = !waiting
        curvePlot.isEnabled = canExport || dragOwnerId == "curve"
        btnCancelIo.isHidden = !(isBusyIo && source != nil)
        btnWritePs.isEnabled = canExport
        btnOpenProject.isEnabled = !busy
        btnSaveProject.isEnabled = canExport
        btnPrevStar.isEnabled = !brightStars.isEmpty
        btnNextStar.isEnabled = !brightStars.isEmpty

        loadingOverlay.isHidden = !waiting
        emptyHintBox.isHidden = !(!waiting && viewport.afterImage == nil)
        renderChip.isHidden = !(!waiting && isRendering && dragOwnerId == nil && !viewport.draggingUPoint)
        dragHintChip.isHidden = !(!maskIsVisible && !waiting && (dragOwnerId != nil || viewport.draggingPan || viewport.draggingUPoint))
        progressBar.indeterminate = isBusyIo
        loadingProgress.indeterminate = isBusyIo
        loadingPctLabel.isHidden = isBusyIo
        btnCancelLoad.isHidden = !(initialLoad || (isBusyIo && source == nil))
        btnCancelLoad.title = initialLoad ? "取消载入" : "取消读取"
        viewport.isBusyIo = isBusyIo

        refreshViewportTools()
        syncStatusIndicator()

        if !isBusyIo && closeAfterIo {
            DispatchQueue.main.async { [weak self] in self?.window?.close() }
        }
    }

    // MARK: - Workspace State Persistence

    func saveWorkspace() {
        guard let win = window else { return }
        var state = WorkspaceState()
        state.x = Double(win.frame.origin.x)
        state.y = Double(win.frame.origin.y)
        state.w = Double(win.frame.size.width)
        state.h = Double(win.frame.size.height)
        state.live = liveSoftEnabled
        state.split = viewport.splitRatio
        state.folds = [
            "quick": quickKnobsCard.isExpanded, "shrink": step1Card.isExpanded,
            "boost": step2Card.isExpanded, "soft": step3Card.isExpanded,
            "local": uPointCard.isExpanded, "history": historyCard.isExpanded,
            "selectFine": starFineDisclosure.isExpanded, "opticsMore": localMoreDisclosure.isExpanded,
            "levels": levelsAdvSection.isExpanded
        ]
        try? FileManager.default.createDirectory(at: AppPaths.dataRoot, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? ProjectIO.saveAtomic(to: AppPaths.workspaceFile) { tmp in try data.write(to: tmp) }
        }
    }

    func loadWorkspace() {
        guard let data = try? Data(contentsOf: AppPaths.workspaceFile), data.count <= 32768,
              let o = try? JSONDecoder().decode(WorkspaceState.self, from: data) else { return }
        if let win = window, o.w >= 1080, o.h >= 680 {
            win.setFrame(NSRect(x: o.x, y: o.y, width: o.w, height: o.h), display: false)
        }
        if o.split >= 0.05 && o.split <= 0.95 { viewport.splitRatio = o.split }
        if let v = o.folds["quick"] { quickKnobsCard.isExpanded = v }
        if let v = o.folds["shrink"] { step1Card.isExpanded = v }
        if let v = o.folds["boost"] { step2Card.isExpanded = v }
        if let v = o.folds["soft"] { step3Card.isExpanded = v }
        if let v = o.folds["local"] { uPointCard.isExpanded = v }
        if let v = o.folds["history"] { historyCard.isExpanded = v }
        if let v = o.folds["selectFine"] { starFineDisclosure.isExpanded = v }
        if let v = o.folds["opticsMore"] { localMoreDisclosure.isExpanded = v }
        if let v = o.folds["levels"] { levelsAdvSection.isExpanded = v }
        liveSoftEnabled = o.live
        swLiveSoft.setOn(o.live)
    }
}

private final class HistoryRowGesture: NSClickGestureRecognizer {
    let index: Int
    init(index: Int, target: AnyObject?, action: Selector?) {
        self.index = index
        super.init(target: target, action: action)
    }
    required init?(coder: NSCoder) { fatalError() }
}
