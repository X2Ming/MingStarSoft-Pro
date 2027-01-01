// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

extension MainWindowController {

    // MARK: - Viewport Callback Wiring

    func wireViewportCallbacks() {
        viewport.onTransformChanged = { [weak self] in
            guard let self = self else { return }
            self.lblZoom.stringValue = "\(Int(round(self.viewport.zoom * 100.0 / Double(max(1, self.divisor)))))%"
        }
        viewport.onPanStateChanged = { [weak self] _ in
            self?.updateImageVisibility()
        }
        viewport.onDismissNativeInspect = { [weak self] in
            self?.endNative(restore: false)
        }
        viewport.onAddUPointAt = { [weak self] kind, cx, cy, option in
            guard let self else { return }
            _ = self.addUPointAt(kind: kind, cx: cx, cy: cy, subtract: option || self.subtractArmed)
        }
        viewport.onSelectUPoint = { [weak self] id in
            guard let self = self else { return }
            self.uPointActiveId = id
            self.refreshUPointPanel()
            self.syncViewportState()
        }
        viewport.onUPointDragStart = { [weak self] in
            guard let self = self else { return }
            self.showMaskInspector(local: true)
            self.resumeMaskRender = (self.debounceTimer?.isValid == true) || self.isRendering || self.renderQueued
            if self.isRendering { self.revision += 1 }
            self.debounceTimer?.invalidate(); self.debounceTimer = nil
            self.renderQueued = false
            self.updateImageVisibility()
            self.updateActionButtons()
            self.updateUPointReadout()
        }
        viewport.onUPointDragging = { [weak self] m, _ in
            guard let self = self else { return }
            if !self.zonePage && m.source == nil && m.sx != nil { m.source = "inherit" }
            if self.maskIsVisible { self.requestLiveMask() } else { self.requestSoftPreview() }
            self.updateUPointReadout()
        }
        viewport.onUPointDragEnd = { [weak self] m, snap, action, moved, commit in
            guard let self = self else { return }
            self.endMaskGesture(keepUntilFrame: commit && moved)
            if commit && moved, let m = m {
                if !self.zonePage && action == "move" { self.snapCenter(m) }
                if !self.zonePage && action == "sample" { self.snapSample(m) }
                self.propagateGroup()
            }
            let changed = commit && moved && m != nil && (snap == nil || !m!.sameAs(snap))
            self.endSoftPreview(keepUntilFrame: changed)
            self.refreshUPointPanel()
            self.updateUPointReadout()
            if !changed && moved && (self.bwMask || self.zoneSolo) { self.requestLiveMask() }
            if changed || self.resumeMaskRender {
                self.resumeMaskRender = false
                if changed { self.historyIndex = -1 }
                self.ready = false
                self.revision += 1
                self.awaitDragResult = true
                if self.viewport.viewMode == 1 { self.setViewMode(0) }
                self.triggerRender(fitAfter: false)
            }
            self.updateImageVisibility()
            self.updateActionButtons()
        }
        viewport.onRightClickSource = { [weak self] viewPt, srcPt in
            if let self, self.uPointAddKind != nil {
                self.uPointAddKind = nil; self.subtractArmed = false
                self.refreshUPointPanel(); self.updateUPointReadout(); self.syncViewportState()
            } else { self?.showStarContextMenu(at: viewPt, sourcePx: srcPt) }
        }
        viewport.onDropFiles = { [weak self] urls in
            self?.handleOpenFiles(urls.map { $0.path })
        }
    }

    // MARK: - Keyboard Shortcuts

    func installKeyboardMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self = self, event.window === self.window else { return event }
            if event.type == .flagsChanged {
                self.optionHeld = event.modifierFlags.contains(.option)
                self.updateUPointReadout()
                return event
            }
            if event.window?.firstResponder is NSTextView { return event }

            if event.type == .keyDown {
                if self.sheetBackdrop != nil {
                    if event.keyCode == 53 { self.closeSheet(); return nil }
                    return event
                }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // Cmd shortcuts
                if mods.contains(.command) {
                    let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
                    if chars == "p" && mods.contains(.shift) {
                        if self.canExport && !self.photoMode { self.showPersonalPresets() }
                        return nil
                    }
                    if chars == "z" {
                        self.browseHistory(redo: mods.contains(.shift))
                        return nil
                    }
                    if chars == "y" {
                        self.browseHistory(redo: true)
                        return nil
                    }
                    if chars == "o" && !self.isBusyIo && !self.isRendering {
                        self.promptOpenTiffPair()
                        return nil
                    }
                    if chars == "s" && self.canExport {
                        self.beginSaveProject()
                        return nil
                    }
                    return event
                }

                // Esc
                if event.keyCode == 53 {
                    if self.nativeShown || self.nativePending { self.endNative(restore: true); return nil }
                    if self.viewport.draggingUPoint { self.viewport.finishUPointDrag(commit: false); return nil }
                    if self.uPointAddKind != nil { self.uPointAddKind = nil; self.subtractArmed = false; self.refreshUPointPanel(); self.updateUPointReadout(); self.syncViewportState(); return nil }
                    if self.historyCard.isExpanded { self.historyCard.isExpanded = false; return nil }
                    return event
                }
                // [ and ] resize active mask
                if (event.keyCode == 33 || event.keyCode == 30) && self.isUPointModeActive() {
                    self.resizeActiveMask(grow: event.keyCode == 30, fine: mods.contains(.shift))
                    return nil
                }
                // M hold -> StarMarks
                if event.keyCode == 46 && !self.zonePage && self.isUPointModeActive() {
                    if !self.showStarHits {
                        self.showStarHits = true
                        self.syncViewportState()
                    }
                    return nil
                }
                // H -> toggle U Point overlay
                if event.keyCode == 4 && self.isUPointModeActive() {
                    self.uPointShowOverlay.toggle()
                    self.refreshUPointPanel()
                    self.syncViewportState()
                    return nil
                }
                // Delete / Backspace -> remove active mask
                if (event.keyCode == 51 || event.keyCode == 117) && self.isUPointModeActive() {
                    if let cur = self.activeUPoint() {
                        self.removeUPoint(id: cur.id)
                        return nil
                    }
                }
                // Space hold -> before compare
                if event.keyCode == 49 && !self.holdBefore && self.viewport.afterImage != nil {
                    self.endNative(restore: false)
                    self.holdBefore = true
                    self.updateImageVisibility()
                    return nil
                }
            } else if event.type == .keyUp {
                if event.keyCode == 46 && self.showStarHits {
                    self.showStarHits = false
                    self.syncViewportState()
                    return nil
                }
                if event.keyCode == 49 && self.holdBefore {
                    self.holdBefore = false
                    self.updateImageVisibility()
                    return nil
                }
            }
            return event
        }
    }

    // MARK: - U Point Panel Builder & Logic

    func isUPointModeActive() -> Bool {
        params.manual && (maskView == 0 || (zonePage && maskView == 1)) && source != nil && viewport.afterImage != nil
    }

    func activeUPoint() -> LocalMask? {
        guard let list = activeMasks, !list.isEmpty else { return nil }
        if let id = uPointActiveId, let found = list.first(where: { $0.id == id }) { return found }
        uPointActiveId = list[0].id
        return list[0]
    }

    func nextUPointId() -> String {
        uPointSerial += 1
        let list = activeMasks ?? []
        while list.contains(where: { $0.id == "u\(uPointSerial)" }) { uPointSerial += 1 }
        return "u\(uPointSerial)"
    }

    func nextUPointName(_ kind: String) -> String {
        let prefix = (kind == "line") ? "控制线 " : "控制点 "
        var n = 1
        let list = activeMasks ?? []
        while list.contains(where: { $0.name == "\(prefix)\(n)" }) { n += 1 }
        return "\(prefix)\(n)"
    }

    func copyGlobalSoftToMask(_ m: LocalMask) {
        guard let d = params.detail else { return }
        m.model = d["model"] ?? 2
        m.amount = (d["amount"] ?? 0) > 0 ? (d["amount"] ?? 240) : spec.grades[1][0]
        m.size = d["size"] ?? 112; m.swell = d["swell"] ?? 100
        m.coreStrength = d["coreStrength"] ?? 100; m.coreBlend = d["coreBlend"] ?? 60; m.midResponse = d["midResponse"] ?? 45
        m.sat = d["sat"] ?? 100; m.threshold = d["threshold"] ?? 19
        m.transition = d["transition"] ?? 50; m.smode = d["smode"] ?? 0
        m.far = d["far"] ?? 28; m.tint = d["tint"] ?? 85; m.comp = d["comp"] ?? 100
        m.lockCore = d["lock"] ?? 1; m.adaptive = d["adaptive"] ?? 1; m.repair = d["repair"] ?? 1
    }

    func buildUPointPanel(in parent: NSStackView) {
        uPointCard = AccordionCard(title: "局部柔焦", expanded: true)
        let body = uPointCard.bodyStack

        // Toolbar: + 控制点 | + 控制线 | 复制 | 显示
        let bar = makeHStack(spacing: 4, alignment: .centerY)
        bar.distribution = .fillEqually
        btnAddPoint = DarkButton("+ 控制点", style: .chip, fontSize: 11) { [weak self] in self?.toggleUPointAddMode("point") }
        btnAddLine = DarkButton("+ 控制线", style: .chip, fontSize: 11) { [weak self] in self?.toggleUPointAddMode("line") }
        btnDupMask = DarkButton("复制", style: .chip, fontSize: 11) { [weak self] in self?.duplicateActiveUPoint() }
        btnToggleOverlay = DarkButton("显示", style: .chip, fontSize: 11) { [weak self] in
            guard let self = self else { return }
            self.uPointShowOverlay.toggle()
            self.refreshUPointPanel()
            self.syncViewportState()
        }
        for b in [btnAddPoint!, btnAddLine!, btnDupMask!, btnToggleOverlay!] {
            b.horizontalPad = 4; b.verticalPad = 5
            bar.addArrangedSubview(b)
        }
        body.addArrangedSubview(bar)
        bar.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        uPointEmptyHint = makeWrappingLabel("点上方「+ 控制点 / 控制线」在画面放置局部蒙版。", size: 11, color: Theme.dim)
        body.addArrangedSubview(uPointEmptyHint)
        uPointEmptyHint.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        // Recessed mask list tray
        uPointListTray = DarkCardView(bg: Theme.track, border: Theme.line, radius: 11)
        uPointListTray.translatesAutoresizingMaskIntoConstraints = false
        uPointListTray.isHidden = true
        let listScroll = NSScrollView()
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.heightAnchor.constraint(lessThanOrEqualToConstant: 148).isActive = true
        let lDoc = FlippedView(); lDoc.translatesAutoresizingMaskIntoConstraints = false
        uPointListStack = makeVStack(spacing: 2, alignment: .leading)
        lDoc.addSubview(uPointListStack)
        listScroll.documentView = lDoc
        uPointListTray.addSubview(listScroll)
        NSLayoutConstraint.activate([
            uPointListStack.topAnchor.constraint(equalTo: lDoc.topAnchor),
            uPointListStack.bottomAnchor.constraint(equalTo: lDoc.bottomAnchor),
            uPointListStack.leadingAnchor.constraint(equalTo: lDoc.leadingAnchor),
            uPointListStack.trailingAnchor.constraint(equalTo: lDoc.trailingAnchor),
            lDoc.widthAnchor.constraint(equalTo: listScroll.contentView.widthAnchor),
            listScroll.topAnchor.constraint(equalTo: uPointListTray.topAnchor, constant: 4),
            listScroll.bottomAnchor.constraint(equalTo: uPointListTray.bottomAnchor, constant: -4),
            listScroll.leadingAnchor.constraint(equalTo: uPointListTray.leadingAnchor, constant: 4),
            listScroll.trailingAnchor.constraint(equalTo: uPointListTray.trailingAnchor, constant: -4)
        ])
        body.addArrangedSubview(uPointListTray)
        uPointListTray.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        // Active mask editor
        uPointEditor = makeVStack(spacing: 6, alignment: .leading)
        uPointEditor.isHidden = true

        // Zone actions (Step 1)
        zoneActionsStack = makeVStack(spacing: 6, alignment: .leading)
        zonePolaritySeg = SegmentedPillControl(items: ["＋ 添加", "− 减去"], selected: 0, height: 26, fontSize: 11.5, radius: 10, inset: 3)
        zonePolaritySeg.translatesAutoresizingMaskIntoConstraints = false
        zonePolaritySeg.onSelectionChanged = { [weak self] i in
            guard let self = self, self.zonePage, let m = self.activeUPoint(), !self.suppressSlider else { return }
            m.polarity = (i == 1) ? "exclude" : "add"
            self.changedSelection()
        }
        zoneActionsStack.addArrangedSubview(zonePolaritySeg)
        zonePolaritySeg.widthAnchor.constraint(equalTo: zoneActionsStack.widthAnchor).isActive = true

        let zBar = makeHStack(spacing: 4, alignment: .centerY)
        zBar.distribution = .fillEqually
        btnZoneReset = DarkButton("重置取样", style: .chip, fontSize: 11) { [weak self] in
            if let m = self?.activeUPoint() { m.sx = nil; m.sy = nil; self?.changedSelection() }
        }
        btnZoneLink = DarkButton("分组联动", style: .chip, fontSize: 11) { [weak self] in self?.chooseGroup(from: self?.btnZoneLink) }
        btnZoneSolo = DarkButton("仅看本点", style: .chip, fontSize: 11) { [weak self] in
            guard let self = self else { return }
            if self.zoneSolo { self.closeMaskPreview() }
            else if self.zoneView { self.zoneSolo = true; self.btnZoneSolo.isActive = true; self.requestLiveMask() }
        }
        for b in [btnZoneReset!, btnZoneLink!, btnZoneSolo!] { b.horizontalPad = 3; zBar.addArrangedSubview(b) }
        zoneActionsStack.addArrangedSubview(zBar)
        zBar.widthAnchor.constraint(equalTo: zoneActionsStack.widthAnchor).isActive = true

        zoneHintLabel = makeWrappingLabel("Ctrl 拖动取样点。按列表顺序应用，后面的区域可修正前面的结果。", size: 11, color: Theme.muted)
        zoneActionsStack.addArrangedSubview(zoneHintLabel)
        zoneHintLabel.widthAnchor.constraint(equalTo: zoneActionsStack.widthAnchor).isActive = true
        uPointEditor.addArrangedSubview(zoneActionsStack)
        zoneActionsStack.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        // Soft actions (Step 3 polarity + 1-4 grades quick bar)
        softActionsStack = makeVStack(spacing: 6, alignment: .leading)
        softActionsStack.addArrangedSubview(makeLabel("作用模式", size: 11.5, weight: .medium, color: Theme.muted))
        uPointPolaritySeg = SegmentedPillControl(items: ["添加柔焦", "替换柔焦", "排除全局"], selected: 0, height: 26, fontSize: 11.5, radius: 10, inset: 3)
        uPointPolaritySeg.translatesAutoresizingMaskIntoConstraints = false
        uPointPolaritySeg.onSelectionChanged = { [weak self] idx in
            guard let self = self, let m = self.activeUPoint(), !self.suppressSlider else { return }
            let p = idx == 2 ? "exclude" : (idx == 1 ? "replace" : "add")
            if m.polarity == p { return }
            m.polarity = p
            self.changedSelection()
        }
        softActionsStack.addArrangedSubview(uPointPolaritySeg)
        uPointPolaritySeg.widthAnchor.constraint(equalTo: softActionsStack.widthAnchor).isActive = true

        let fgWrap = makeVStack(spacing: 4, alignment: .leading)
        uPointGradeSeg = SegmentedPillControl(items: ["1 号", "2 号", "3 号", "4 号"], selected: 1, height: 24, fontSize: 11, radius: 9, inset: 2)
        uPointGradeSeg.translatesAutoresizingMaskIntoConstraints = false
        uPointGradeSeg.onSelectionChanged = { [weak self] idx in
            guard let self = self, let m = self.activeUPoint(), idx < self.spec.grades.count else { return }
            let g = self.spec.grades[idx]
            m.model = 2; m.amount = g[0]; m.size = g[1]; m.swell = g[2]
            self.changedSelection()
        }
        fgWrap.addArrangedSubview(uPointGradeSeg)
        uPointGradeSeg.widthAnchor.constraint(equalTo: fgWrap.widthAnchor).isActive = true
        uPointFilterGradesWrap = fgWrap
        softActionsStack.addArrangedSubview(fgWrap)
        fgWrap.widthAnchor.constraint(equalTo: softActionsStack.widthAnchor).isActive = true
        uPointEditor.addArrangedSubview(softActionsStack)
        softActionsStack.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        // Opacity slider
        upSlOp = addUPointSlider(to: uPointEditor, id: "up.op", label: "不透明度 Op", min: 0, max: 100, val: 100, unit: "%") { [weak self] v in
            self?.activeUPoint()?.op = v
        }

        // Star actions (Step 2 & Step 3)
        starActionsStack = makeVStack(spacing: 6, alignment: .leading)
        boostActionsStack = makeVStack(spacing: 5, alignment: .leading)
        boostActionsStack.addArrangedSubview(makeLabel("作用范围", size: 11.5, weight: .medium, color: Theme.muted))
        boostChoiceSeg = SegmentedPillControl(items: ["＋ 添加", "− 减去"], selected: 0, height: 26, fontSize: 11.5, radius: 10, inset: 3)
        boostChoiceSeg.translatesAutoresizingMaskIntoConstraints = false
        boostChoiceSeg.onSelectionChanged = { [weak self] i in
            guard let self = self, let m = self.activeUPoint(), !self.suppressSlider else { return }
            m.polarity = (i == 1) ? "exclude" : "add"
            self.changedSelection()
        }
        boostActionsStack.addArrangedSubview(boostChoiceSeg)
        boostChoiceSeg.widthAnchor.constraint(equalTo: boostActionsStack.widthAnchor).isActive = true
        starActionsStack.addArrangedSubview(boostActionsStack)
        boostActionsStack.widthAnchor.constraint(equalTo: starActionsStack.widthAnchor).isActive = true

        starActionsStack.addArrangedSubview(makeLabel("选星来源", size: 11.5, weight: .medium, color: Theme.muted))
        sourceChoiceSeg = SegmentedPillControl(items: ["继承全局", "跟随强化", "原始星表", "仅指定"], selected: 0, height: 25, fontSize: 11, radius: 9, inset: 2)
        sourceChoiceSeg.translatesAutoresizingMaskIntoConstraints = false
        sourceChoiceSeg.onSelectionChanged = { [weak self] i in
            guard let self = self, let m = self.activeUPoint(), !self.suppressSlider else { return }
            let sources = ["inherit", "follow", "original", "only"]
            if i >= 0 && i < sources.count { m.source = sources[i]; self.changedSelection() }
        }
        starActionsStack.addArrangedSubview(sourceChoiceSeg)
        sourceChoiceSeg.widthAnchor.constraint(equalTo: starActionsStack.widthAnchor).isActive = true

        let sBar = makeHStack(spacing: 4, alignment: .centerY)
        sBar.distribution = .fillEqually
        btnPinSample = DarkButton("锁定取样", style: .chip, fontSize: 11) { [weak self] in self?.toggleSample() }
        btnLinkPoint = DarkButton("分组联动", style: .chip, fontSize: 11) { [weak self] in self?.chooseGroup(from: self?.btnLinkPoint) }
        let btnClearManual = DarkButton("清空手选", style: .chip, fontSize: 11) { [weak self] in
            if let m = self?.activeUPoint() { m.include = nil; m.exclude = nil; self?.changedSelection() }
        }
        for b in [btnPinSample!, btnLinkPoint!, btnClearManual] { b.horizontalPad = 3; sBar.addArrangedSubview(b) }
        starActionsStack.addArrangedSubview(sBar)
        sBar.widthAnchor.constraint(equalTo: starActionsStack.widthAnchor).isActive = true

        selectionHintLabel = makeWrappingLabel("右键单星 · 加入 0 / 排除 0   按住 M 看权重", size: 11, color: Theme.muted)
        starActionsStack.addArrangedSubview(selectionHintLabel)
        selectionHintLabel.widthAnchor.constraint(equalTo: starActionsStack.widthAnchor).isActive = true
        uPointEditor.addArrangedSubview(starActionsStack)
        starActionsStack.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        // Size & Gap sliders
        let szWrap = makeVStack(spacing: 0, alignment: .leading)
        upSlSize = addUPointSlider(to: szWrap, id: "up.size", label: "整体大小", min: 0.05, max: 300, val: 16, unit: "%", precision: 100) { [weak self] v in
            guard let self = self, let m = self.activeUPoint(), m.kind == "point" else { return }
            let cur = max(0.0005, max(m.rx, m.ry))
            let k = (Double(v) / 10000.0) / cur
            m.rx = uClamp(m.rx * k, 0.0005, 3)
            m.ry = uClamp(m.ry * k, 0.0005, 3)
            self.syncViewportState()
        }
        uPointPointSizeWrap = szWrap
        uPointEditor.addArrangedSubview(szWrap)
        szWrap.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        let gapWrap = makeVStack(spacing: 0, alignment: .leading)
        upSlGap = addUPointSlider(to: gapWrap, id: "up.gap", label: "过渡宽度", min: 0.05, max: 300, val: 12, unit: "%", precision: 100) { [weak self] v in
            guard let self = self, let m = self.activeUPoint(), m.kind == "line" else { return }
            m.gap = uClamp(Double(v) / 10000.0, 0.0005, 3)
            self.syncViewportState()
        }
        uPointLineGapWrap = gapWrap
        gapWrap.isHidden = true
        uPointEditor.addArrangedSubview(gapWrap)
        gapWrap.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        // Selection fine tuning (Lm, Chr, Df)
        starFineDisclosure = DarkDisclosureSection(title: "选星微调      Lm · Chr · Df", expanded: false, fontSize: 11.5)
        upSlLm = addUPointSlider(to: starFineDisclosure.bodyStack, id: "up.lm", label: "亮度贴合 Lm", min: 0, max: 100, val: 50, unit: "%") { [weak self] v in self?.activeUPoint()?.lm = v }
        upSlChr = addUPointSlider(to: starFineDisclosure.bodyStack, id: "up.chr", label: "色度贴合 Chr", min: 0, max: 100, val: 50, unit: "%") { [weak self] v in self?.activeUPoint()?.chr = v }
        let dfWrap = makeVStack(spacing: 0, alignment: .leading)
        upSlDf = addUPointSlider(to: dfWrap, id: "up.df", label: "边缘扩散 Df", min: 0, max: 100, val: 50, unit: "%") { [weak self] v in
            self?.activeUPoint()?.df = v
            self?.syncViewportState()
        }
        uPointDfWrap = dfWrap
        starFineDisclosure.bodyStack.addArrangedSubview(dfWrap)
        dfWrap.widthAnchor.constraint(equalTo: starFineDisclosure.bodyStack.widthAnchor).isActive = true
        uPointEditor.addArrangedSubview(starFineDisclosure)
        starFineDisclosure.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        // Per-control-point optical recipe card
        uPointEffectCard = DarkCardView(bg: Theme.mod2, border: Theme.line, radius: 11)
        uPointEffectCard.translatesAutoresizingMaskIntoConstraints = false
        let eff = makeVStack(spacing: 6, alignment: .leading)
        let effHdr = makeHStack(spacing: 6, alignment: .centerY)
        uPointEffectTitle = makeLabel("柔焦镜", size: 12, weight: .semibold, color: Theme.text)
        effHdr.addArrangedSubview(uPointEffectTitle)
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let syncBtn = DarkButton("同步全局", style: .ghost, fontSize: 11) { [weak self] in
            guard let self = self, let m = self.activeUPoint() else { return }
            self.copyGlobalSoftToMask(m)
            self.changedSelection()
        }
        effHdr.addArrangedSubview(sp); effHdr.addArrangedSubview(syncBtn)
        eff.addArrangedSubview(effHdr)
        effHdr.widthAnchor.constraint(equalTo: eff.widthAnchor).isActive = true

        let fcWrap = makeVStack(spacing: 5, alignment: .leading)
        upSlSwell = addUPointSlider(to: fcWrap, id: "up.swell", label: "星核膨胀", min: 0, max: 200, val: 100, unit: "%") { [weak self] v in
            guard let self = self, let m = self.activeUPoint() else { return }
            m.swell = v; self.updateUPointFilterLocks(m); self.showUPointGrade(m)
        }
        upSlCoreStr = addUPointSlider(to: fcWrap, id: "up.coreStr", label: "星核强度", min: 0, max: 200, val: 100, unit: "%") { [weak self] v in
            guard let self = self, let m = self.activeUPoint() else { return }
            m.coreStrength = v; self.updateUPointFilterLocks(m)
        }
        upSlCoreBlend = addUPointSlider(to: fcWrap, id: "up.coreBlend", label: "核晕过渡", min: 0, max: 100, val: 60, unit: "%") { [weak self] v in
            self?.activeUPoint()?.coreBlend = v
        }
        upSlMidResp = addUPointSlider(to: fcWrap, id: "up.midResp", label: "中暗星响应", min: 0, max: 100, val: 45, unit: "%") { [weak self] v in
            guard let self = self, let m = self.activeUPoint() else { return }
            m.midResponse = v; self.params.opticalKnee = true
        }
        uPointFilterCoreWrap = fcWrap
        eff.addArrangedSubview(fcWrap)
        fcWrap.widthAnchor.constraint(equalTo: eff.widthAnchor).isActive = true

        upSlAmt = addUPointSlider(to: eff, id: "up.amt", label: "柔焦强度", min: 0, max: 1000, val: 240, unit: "%") { [weak self] v in
            guard let self = self, let m = self.activeUPoint() else { return }
            m.amount = v; self.showUPointGrade(m); self.refreshUPointListOnly()
        }
        upSlRange = addUPointSlider(to: eff, id: "up.range", label: "扩散范围", min: 55, max: 300, val: 112, unit: "%") { [weak self] v in
            guard let self = self, let m = self.activeUPoint() else { return }
            m.size = v; self.showUPointGrade(m)
        }
        upSlThr = addUPointSlider(to: eff, id: "up.thr", label: "亮星门槛", min: 15, max: 100, val: 19, unit: "") { [weak self] v in
            self?.activeUPoint()?.threshold = v
        }
        upSlThr.customFormatter = { v in String(format: "%.1f", Double(v) / 10.0) }
        upSlThr.updateLabel()

        upSlSat = addUPointSlider(to: eff, id: "up.sat", label: "星色饱和度", min: 0, max: 200, val: 100, unit: "%") { [weak self] v in self?.activeUPoint()?.sat = v }
        upSlWarmth = addUPointSlider(to: eff, id: "up.warmth", label: "局部色温", min: -100, max: 100, val: 0, unit: "") { [weak self] v in self?.activeUPoint()?.warmth = v }
        upSlHue = addUPointSlider(to: eff, id: "up.hue", label: "局部色相", min: -45, max: 45, val: 0, unit: "°") { [weak self] v in self?.activeUPoint()?.hue = v }

        localMoreDisclosure = DarkDisclosureSection(title: "更多本点光学参数（混合模式 / 保色 / 护核）", expanded: false, fontSize: 11)
        let more = localMoreDisclosure.bodyStack
        let farWrap = makeVStack(spacing: 4, alignment: .leading)
        upSlFar = addUPointSlider(to: farWrap, id: "up.far", label: "远晕占比", min: 0, max: 100, val: 28, unit: "%") { [weak self] v in self?.activeUPoint()?.far = v }
        uPointFarWrap = farWrap
        more.addArrangedSubview(farWrap)
        farWrap.widthAnchor.constraint(equalTo: more.widthAnchor).isActive = true

        let psfWrap = makeVStack(spacing: 4, alignment: .leading)
        let rLock = makeSwitchRow(title: "锁定星核", titleSize: 11.5)
        upSwLock = rLock.toggle
        upSwLock.onToggled = { [weak self] on in guard let s = self, !s.suppressSlider else { return }; s.activeUPoint()?.lockCore = on ? 1 : 0; s.parametersChanged() }
        let rAdap = makeSwitchRow(title: "自适应星肩", titleSize: 11.5)
        upSwAdaptive = rAdap.toggle
        upSwAdaptive.onToggled = { [weak self] on in guard let s = self, !s.suppressSlider else { return }; s.activeUPoint()?.adaptive = on ? 1 : 0; s.parametersChanged() }
        psfWrap.addArrangedSubview(rLock.container); psfWrap.addArrangedSubview(rAdap.container)
        rLock.container.widthAnchor.constraint(equalTo: psfWrap.widthAnchor).isActive = true
        rAdap.container.widthAnchor.constraint(equalTo: psfWrap.widthAnchor).isActive = true
        uPointPsfWrap = psfWrap
        more.addArrangedSubview(psfWrap)
        psfWrap.widthAnchor.constraint(equalTo: more.widthAnchor).isActive = true

        upSlTint = addUPointSlider(to: more, id: "up.tint", label: "光晕保色", min: 0, max: 100, val: 85, unit: "%") { [weak self] v in self?.activeUPoint()?.tint = v }
        upSlComp = addUPointSlider(to: more, id: "up.comp", label: "背景补偿", min: 0, max: 200, val: 100, unit: "%") { [weak self] v in self?.activeUPoint()?.comp = v }
        let rRep = makeSwitchRow(title: "修复星晕断层", titleSize: 11.5)
        upSwRepair = rRep.toggle
        upSwRepair.onToggled = { [weak self] on in guard let s = self, !s.suppressSlider else { return }; s.activeUPoint()?.repair = on ? 1 : 0; s.parametersChanged() }
        more.addArrangedSubview(rRep.container)
        rRep.container.widthAnchor.constraint(equalTo: more.widthAnchor).isActive = true

        more.addArrangedSubview(makeLabel("本点混合模式", size: 11, color: Theme.muted))
        uPointSmodeSeg = SegmentedPillControl(items: ["滤色", "线性减淡", "颜色减淡", "变亮"], selected: 0, height: 24, fontSize: 11, radius: 9, inset: 2)
        uPointSmodeSeg.translatesAutoresizingMaskIntoConstraints = false
        uPointSmodeSeg.onSelectionChanged = { [weak self] idx in
            guard let self = self, let m = self.activeUPoint(), m.smode != idx else { return }
            m.smode = idx
            self.changedSelection()
        }
        more.addArrangedSubview(uPointSmodeSeg)
        uPointSmodeSeg.widthAnchor.constraint(equalTo: more.widthAnchor).isActive = true

        eff.addArrangedSubview(localMoreDisclosure)
        localMoreDisclosure.widthAnchor.constraint(equalTo: eff.widthAnchor).isActive = true
        uPointEffectCard.addSubview(eff)
        NSLayoutConstraint.activate([
            eff.topAnchor.constraint(equalTo: uPointEffectCard.topAnchor, constant: 9),
            eff.bottomAnchor.constraint(equalTo: uPointEffectCard.bottomAnchor, constant: -9),
            eff.leadingAnchor.constraint(equalTo: uPointEffectCard.leadingAnchor, constant: 10),
            eff.trailingAnchor.constraint(equalTo: uPointEffectCard.trailingAnchor, constant: -10)
        ])

        uPointEditor.addArrangedSubview(uPointEffectCard)
        uPointEffectCard.widthAnchor.constraint(equalTo: uPointEditor.widthAnchor).isActive = true

        body.addArrangedSubview(uPointEditor)
        uPointEditor.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        parent.addArrangedSubview(uPointCard)
        uPointCard.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true
    }

    private func addUPointSlider(to host: NSStackView, id: String, label: String, min: Double, max: Double, val: Double, unit: String, precision: Int = 1, onSet: @escaping (Int) -> Void) -> ValueSliderRow {
        let row = ValueSliderRow(label: label, min: min, max: max, value: val, unit: unit, precision: precision)
        row.onDragStart = { [weak self] in self?.beginAdjustment(id) }
        row.onDragEnd = { [weak self] in self?.endAdjustment(id) }
        row.onIntChanged = { [weak self] v in
            guard let self = self, !self.suppressSlider else { return }
            onSet(v)
            self.parametersChanged()
        }
        host.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: host.widthAnchor).isActive = true
        return row
    }

    func showMaskInspector(local: Bool) {
        guard params.manual else { return }
        if !local && zoneSolo { closeMaskPreview() }
        scopeChoice[params.step] = local
        if local { uPointCard.isExpanded = true }
        placeStarPanel()
        inspectorScroll.contentView.scroll(to: .zero)
    }

    func placeStarPanel() {
        let can = params.manual && (maskView == 0 || (zonePage && maskView == 1))
        let hasMasks = !(activeMasks?.isEmpty ?? true)
        let local = can && (scopeChoice[params.step] ?? hasMasks)
        scopeSeg.isHidden = !(can && !zonePage)
        zoneScopeSeg.isHidden = !(can && zonePage)
        zoneScopeSeg.setSelectedIndex(local ? 1 : 0, silent: true)
        scopeSeg.setSelectedIndex(local ? 1 : 0, silent: true)
        rangeSummary.isHidden = !local || zonePage || !StarRange.active(params.detail ?? [:], params.step)
        uPointCard.isHidden = !local
        for i in 0..<3 { stepPages[i].isHidden = photoMode || local || params.step != i + 1 }
        photoPane.isHidden = !photoMode || local
        uPointCard.titleLabel.stringValue = legacyMasks ? "旧版蒙版" : "子蒙版"
        uPointEmptyHint.stringValue = "放置控制点或线进行加选，按住 Option 减选。只有减选时，其余区域生效。"
    }

    func toggleUPointAddMode(_ kind: String) {
        guard isUPointModeActive() else { return }
        uPointAddKind = (uPointAddKind == kind) ? nil : kind
        subtractArmed = uPointAddKind != nil && (optionHeld || NSEvent.modifierFlags.contains(.option))
        if uPointAddKind != nil { uPointShowOverlay = true; showMaskInspector(local: true) }
        refreshUPointPanel()
        updateUPointReadout()
        syncViewportState()
    }

    func addUPointAt(kind: String, cx: Double, cy: Double, subtract: Bool = false) -> LocalMask? {
        if params.detail == nil { params.detail = fromQuick() }
        var list = activeMasks ?? []
        if list.count >= 32 {
            showNotice(title: "MingStarSoft", message: "每个滤镜最多有 32 个子蒙版。")
            return nil
        }
        ensureFilter()
        let m = LocalMask()
        m.id = nextUPointId()
        m.name = nextUPointName(kind)
        m.kind = (kind == "line") ? "line" : "point"
        m.polarity = subtract ? "exclude" : "add"
        m.source = zonePage ? nil : "inherit"
        m.on = true
        m.cx = uClamp(cx, 0, 1); m.cy = uClamp(cy, 0, 1)
        m.rx = 0.16; m.ry = 0.16; m.gap = 0.12; m.angle = 0
        m.op = 100; m.lm = 50; m.chr = 50; m.df = 50
        if !zonePage {
            if legacyMasks { copyGlobalSoftToMask(m); m.model = 2 }
            snapCenter(m)
        }
        list.append(m)
        activeMasks = list
        uPointActiveId = m.id
        showMaskInspector(local: true)
        subtractArmed = false
        if list.count >= 32 { uPointAddKind = nil }
        uPointShowOverlay = true
        refreshUPointPanel()
        syncViewportState()
        updateUPointReadout()
        parametersChanged()
        return m
    }

    func duplicateActiveUPoint() {
        guard let cur = activeUPoint() else { return }
        var list = activeMasks ?? []
        if list.count >= 32 { showNotice(title: "MingStarSoft", message: "每个滤镜最多有 32 个子蒙版。"); return }
        let copy = cur.clone()
        copy.id = nextUPointId()
        copy.include = nil; copy.exclude = nil; copy.anchor = nil; copy.sx = nil; copy.sy = nil; copy.group = nil
        if copy.source == "only" { copy.source = "inherit" }
        copy.name = nextUPointName(copy.kind)
        copy.cx = uClamp(copy.cx + 0.04, 0.04, 0.96)
        copy.cy = uClamp(copy.cy + 0.04, 0.04, 0.96)
        list.append(copy)
        activeMasks = list
        uPointActiveId = copy.id
        showMaskInspector(local: true)
        uPointShowOverlay = true
        refreshUPointPanel()
        syncViewportState()
        parametersChanged()
    }

    func removeUPoint(id: String) {
        guard var list = activeMasks, let idx = list.firstIndex(where: { $0.id == id }) else { return }
        list.remove(at: idx)
        uPointCounts.removeValue(forKey: id)
        if list.isEmpty {
            activeMasks = nil; uPointActiveId = nil
        } else {
            activeMasks = list
            if uPointActiveId == id { uPointActiveId = list[min(idx, list.count - 1)].id }
        }
        refreshUPointPanel()
        syncViewportState()
        parametersChanged()
    }

    func resizeActiveMask(grow: Bool, fine: Bool) {
        guard isUPointModeActive(), !isBusyIo, !viewport.draggingUPoint, dragOwnerId == nil, let m = activeUPoint() else { return }
        var k = fine ? 1.025 : 1.12
        if !grow { k = 1.0 / k }
        if m.kind == "line" { m.gap = uClamp(m.gap * k, 0.0005, 3) }
        else {
            k = uClamp(k, 0.0005 / min(m.rx, m.ry), 3.0 / max(m.rx, m.ry))
            m.rx *= k; m.ry *= k
        }
        changedSelection()
    }

    func formatUPointBadge(_ m: LocalMask) -> String {
        if !legacyMasks {
            let count = zonePage ? "" : " · \(uPointCounts[m.id] ?? 0) 颗"
            return (m.polarity == "exclude" ? "− 减去 " : "＋ 添加 ") + "\(m.op)%" + count
        }
        if zonePage {
            return ((m.group?.isEmpty == false) ? "联动 · " : "") + (m.polarity == "exclude" ? "压黑 " : "提白 ") + "\(m.op)%"
        }
        var tag: String
        if m.polarity == "exclude" { tag = "排除全局" }
        else if m.model == 0 { tag = "经典 \(m.amount)%" }
        else if m.model == 1 { tag = "PSF \(m.amount)%" }
        else {
            let gi = spec.grades.firstIndex(where: { m.amount == $0[0] && m.size == $0[1] && m.swell == $0[2] }) ?? -1
            tag = gi >= 0 ? "\(gi + 1)号镜" : "柔焦镜 \(m.amount)%"
        }
        if boostPage { tag = m.polarity == "exclude" ? "排除强化" : "仅强化" }
        else if m.polarity == "replace" { tag = "替换 · " + tag }
        if let g = m.group, !g.isEmpty { tag = "联动 · " + tag }
        if let cnt = uPointCounts[m.id] { tag += " · \(cnt)颗" }
        return tag
    }

    func refreshUPointListOnly() {
        for v in uPointListStack.arrangedSubviews { uPointListStack.removeArrangedSubview(v); v.removeFromSuperview() }
        let list = activeMasks ?? []
        let has = !list.isEmpty
        uPointEmptyHint.isHidden = has
        uPointListTray.isHidden = !has
        guard has else { return }
        let activeId = activeUPoint()?.id
        for m in list {
            let isSel = (m.id == activeId)
            let row = DarkCardView(bg: isSel ? Theme.mod2 : .clear, border: .clear, radius: 8)
            row.translatesAutoresizingMaskIntoConstraints = false
            let h = makeHStack(spacing: 6, alignment: .centerY)
            let ind = NSView(); ind.wantsLayer = true
            ind.layer?.backgroundColor = (isSel ? Theme.porcelain : .clear).cgColor
            ind.layer?.cornerRadius = 1.25
            ind.translatesAutoresizingMaskIntoConstraints = false
            ind.widthAnchor.constraint(equalToConstant: 2.5).isActive = true
            ind.heightAnchor.constraint(equalToConstant: 14).isActive = true

            let sw = SquishToggle(width: 28, height: 16, isOn: m.on)
            let capId = m.id
            sw.onToggled = { [weak self] on in
                guard let self = self, let cur = self.activeMasks?.first(where: { $0.id == capId }) else { return }
                cur.on = on
                self.changedSelection()
            }
            let icon = (m.kind == "line") ? "╱ " : "◎ "
            let nameLbl = makeLabel(icon + m.name, size: 11.5, weight: isSel ? .semibold : .regular, color: m.on ? (isSel ? Theme.porcelain : Theme.text) : Theme.dim)
            let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let badgeLbl = makeLabel(formatUPointBadge(m), size: 10.5, color: isSel ? Theme.porcelain : Theme.dim, mono: true)
            let delBtn = DarkButton("×", style: .ghost, fontSize: 13) { [weak self] in self?.removeUPoint(id: capId) }
            delBtn.horizontalPad = 4; delBtn.verticalPad = 1

            h.addArrangedSubview(ind); h.addArrangedSubview(sw); h.addArrangedSubview(nameLbl)
            h.addArrangedSubview(sp); h.addArrangedSubview(badgeLbl); h.addArrangedSubview(delBtn)
            row.addSubview(h)
            NSLayoutConstraint.activate([
                h.topAnchor.constraint(equalTo: row.topAnchor, constant: 5),
                h.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -5),
                h.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 6),
                h.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -5)
            ])
            row.addGestureRecognizer(MaskRowTap(id: capId, target: self, action: #selector(onTapMaskRow(_:))))
            uPointListStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: uPointListStack.widthAnchor).isActive = true
        }
    }

    @objc private func onTapMaskRow(_ sender: MaskRowTap) {
        guard uPointActiveId != sender.maskId else { return }
        uPointActiveId = sender.maskId
        refreshUPointPanel()
        syncViewportState()
    }

    func updateUPointFilterLocks(_ m: LocalMask) {
        let locked = (m.model == 2 && m.swell == 0)
        upSlCoreStr.isEnabled = !locked
        upSlCoreBlend.isEnabled = !(locked || m.coreStrength == 0)
    }

    func showUPointGrade(_ m: LocalMask) {
        let idx = m.model == 2 ? (spec.grades.firstIndex(where: { m.amount == $0[0] && m.size == $0[1] && m.swell == $0[2] }) ?? -1) : -1
        uPointGradeSeg.setSelectedIndex(idx, silent: true)
    }

    func refreshUPointPanel() {
        filterPanel?.refresh()
        placeStarPanel()
        let list = activeMasks ?? []
        let total = list.count, onCount = list.filter { $0.on }.count
        uPointCard.setSummary(total == 0 ? "0 / 32" : "\(total) / 32 · \(onCount) 启用")
        btnAddPoint.isActive = (uPointAddKind == "point")
        btnAddLine.isActive = (uPointAddKind == "line")
        btnDupMask.isEnabled = (total > 0 && total < 32)
        btnAddPoint.isEnabled = (total < 32)
        btnAddLine.isEnabled = (total < 32)
        btnCanvasPoint.isActive = (uPointAddKind == "point")
        btnCanvasLine.isActive = (uPointAddKind == "line")
        btnToggleOverlay.isActive = uPointShowOverlay
        btnToggleOverlay.title = uPointShowOverlay ? "显示" : "隐藏"

        refreshUPointListOnly()
        refreshViewportTools()

        guard let m = activeUPoint() else {
            uPointEditor.isHidden = true
            return
        }
        uPointEditor.isHidden = false

        let isPoint = (m.kind == "point")
        let isAdd = legacyMasks && m.polarity != "exclude" && !boostPage && !zonePage
        softActionsStack.isHidden = !legacyMasks || boostPage || zonePage
        boostActionsStack.isHidden = zonePage || (!boostPage && legacyMasks)
        zoneHintLabel.stringValue = legacyMasks ? "旧版蒙版 · 添加提白，减去压黑" : "Ctrl 拖动取样。先合并加选，再扣除减选。"
        starActionsStack.isHidden = zonePage
        zoneActionsStack.isHidden = !zonePage
        starFineDisclosure.headerLabel.stringValue = zonePage ? "亮度、色度与羽化" : "选星微调      Lm · Chr · Df"

        if zonePage {
            starFineDisclosure.isExpanded = true
            zonePolaritySeg.setSelectedIndex(m.polarity == "exclude" ? 1 : 0, silent: true)
            btnZoneReset.isEnabled = (m.sx != nil)
            btnZoneLink.title = (m.group?.isEmpty == false) ? "取消联动" : "分组联动"
            btnZoneSolo.isHidden = (maskView != 1)
            btnZoneSolo.isActive = zoneSolo
        } else {
            boostChoiceSeg.setSelectedIndex(m.polarity == "exclude" ? 1 : 0, silent: true)
            let sources = ["inherit", "follow", "original", "only"]
            sourceChoiceSeg.setSelectedIndex(max(0, sources.firstIndex(of: m.source ?? "inherit") ?? 0), silent: true)
            let hasAnchor = !(m.anchor?.isEmpty ?? true)
            btnPinSample.isActive = hasAnchor
            btnPinSample.title = hasAnchor ? "解除锁定" : "锁定取样"
            btnLinkPoint.title = (m.group?.isEmpty == false) ? "取消联动" : "分组联动"
            let nInc = m.include?.count ?? 0, nExc = m.exclude?.count ?? 0
            selectionHintLabel.stringValue = unmatchedIds.contains(m.id)
                ? "取样或指定星已失配，请重新选择。"
                : "右键单星  ·  加入 \(nInc)  /  排除 \(nExc)    按住 M 看权重"
        }

        uPointPointSizeWrap.isHidden = !isPoint
        uPointDfWrap.isHidden = !isPoint
        uPointLineGapWrap.isHidden = isPoint
        uPointEffectCard.isHidden = !isAdd
        uPointFilterGradesWrap.isHidden = !(isAdd && m.model == 2)
        uPointFilterCoreWrap.isHidden = !(isAdd && m.model == 2)
        uPointPsfWrap.isHidden = !(isAdd && m.model == 1)
        uPointFarWrap.isHidden = !(isAdd && m.model == 0)

        uPointPolaritySeg.setSelectedIndex(m.polarity == "exclude" ? 2 : (m.polarity == "replace" ? 1 : 0), silent: true)
        uPointEffectTitle.stringValue = m.model == 2 ? "柔焦镜" : legacyOpticsName(m.model)
        uPointSmodeSeg.setSelectedIndex(m.smode, silent: true)
        showUPointGrade(m)

        let prev = suppressSlider; suppressSlider = true
        upSlSize.intValue = Int((uClamp(max(m.rx, m.ry) * 100.0, 0.05, 300.0) * 100.0).rounded())
        upSlGap.intValue = Int((uClamp(m.gap * 100.0, 0.05, 300.0) * 100.0).rounded())
        upSlOp.intValue = m.op; upSlLm.intValue = m.lm; upSlChr.intValue = m.chr; upSlDf.intValue = m.df
        upSlAmt.intValue = m.amount; upSlRange.intValue = m.size; upSlSwell.intValue = m.swell
        upSlCoreStr.intValue = m.coreStrength; upSlCoreBlend.intValue = m.coreBlend; upSlMidResp.intValue = m.midResponse
        upSlThr.intValue = m.threshold; upSlSat.intValue = m.sat; upSlWarmth.intValue = m.warmth; upSlHue.intValue = m.hue
        upSlFar.intValue = m.far; upSlTint.intValue = m.tint; upSlComp.intValue = m.comp
        upSwLock.setOn(m.lockCore != 0); upSwAdaptive.setOn(m.adaptive != 0); upSwRepair.setOn(m.repair != 0)
        updateUPointFilterLocks(m)
        suppressSlider = prev
    }

    func changedSelection() {
        refreshUPointPanel()
        syncViewportState()
        parametersChanged()
    }

    func propagateGroup() {
        guard params.manual, let m = activeUPoint(), let grp = m.group, !grp.isEmpty, let list = activeMasks else { return }
        for item in list where item !== m && item.group == grp {
            item.syncRecipe(from: m)
        }
    }

    func chooseGroup(from anchorView: NSView?) {
        guard let m = activeUPoint(), let list = activeMasks else { return }
        if let grp = m.group, !grp.isEmpty { m.group = nil; changedSelection(); return }
        if list.count < 2 {
            (zonePage ? zoneHintLabel : selectionHintLabel).stringValue = "添加或复制第二个区域后再联动。"
            return
        }
        let menu = NSMenu()
        for c in list where c !== m {
            let item = NSMenuItem(title: "与 \(c.name) 联动，采用其参数", action: #selector(linkGroupMenuAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = c
            menu.addItem(item)
        }
        if let v = anchorView { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: v) }
    }

    @objc private func linkGroupMenuAction(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? LocalMask, let m = activeUPoint() else { return }
        let g = target.group ?? ("g" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())
        m.group = g; target.group = g
        m.syncRecipe(from: target)
        changedSelection()
    }

    func updateUPointReadout() {
        let minus = optionHeld || (uPointAddKind != nil && subtractArmed)
        let sign = minus ? "− " : "＋ "
        let pointButtons: [DarkButton?] = [btnCanvasPoint, btnAddPoint]
        let lineButtons: [DarkButton?] = [btnCanvasLine, btnAddLine]
        for case let button? in pointButtons where button.title != sign + "控制点" { button.title = sign + "控制点" }
        for case let button? in lineButtons where button.title != sign + "控制线" { button.title = sign + "控制线" }
        if !viewport.draggingUPoint, let kind = uPointAddKind, isUPointModeActive() {
            uPointReadoutLabel.stringValue = (minus ? "− 减去" : "＋ 添加") + (kind == "line" ? "控制线" : "控制点") + "  ·  空白处连续放置，拖动手柄调整" + (minus ? "" : "  ·  Option 减去") + "  ·  Esc 退出"
            uPointReadoutChip.isHidden = false
            return
        }
        if viewport.draggingUPoint, let src = source, let m = activeUPoint() {
            let unit = Double(min(src.width, src.height))
            let deg = Int((m.angle * 180.0 / .pi).rounded())
            if m.kind == "point" {
                let dw = Int((2.0 * m.rx * unit).rounded()), dh = Int((2.0 * m.ry * unit).rounded())
                uPointReadoutLabel.stringValue = "\(m.name)  ·  \(dw) × \(dh) px  ·  扩散 \(m.df)%" + (deg != 0 ? "  ·  \(deg)°" : "")
            } else {
                let gp = Int((m.gap * unit).rounded())
                uPointReadoutLabel.stringValue = "\(m.name)  ·  过渡 \(gp) px  ·  角度 \(deg)°"
            }
            uPointReadoutChip.isHidden = false
            return
        }
        uPointReadoutChip.isHidden = true
    }

    // MARK: - Star Picker (stars.idx & hits.bin) + Right-click Star Menu

    struct StarHit { let key: String; let x: Double; let y: Double }

    func clearPicker() {
        viewport.clearRange()
        scopeChoice = [nil, nil, nil, nil]
        pickerData = nil; smallPicker = nil; pickerJobPath = nil
        marks.removeAll(); unmatchedIds.removeAll(); showStarHits = false
    }

    func readPicker(dir: URL) {
        if pickerJobPath != dir.path { clearPicker(); pickerJobPath = dir.path }
        marks.removeAll(); unmatchedIds.removeAll()
        let idxURL = dir.appendingPathComponent("stars.idx")
        if pickerData == nil, let d = try? Data(contentsOf: idxURL) { pickerData = d }
        if smallPicker == nil { smallPicker = try? Data(contentsOf: dir.appendingPathComponent("small.idx"), options: .mappedIfSafe) }
        let hitURL = dir.appendingPathComponent("hits.bin")
        guard let hitData = try? Data(contentsOf: hitURL), hitData.count >= 4 else { return }
        var pos = 0
        func readI32() -> Int? {
            guard pos + 4 <= hitData.count else { return nil }
            let v = hitData.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: pos, as: Int32.self).littleEndian }
            pos += 4; return Int(v)
        }
        guard let count = readI32(), count >= 0, count <= 33 else { return }
        for _ in 0..<count {
            guard let len = readI32(), len >= 0, len <= 256, pos + len + 5 <= hitData.count else { return }
            let key = String(data: hitData.subdata(in: pos..<(pos + len)), encoding: .utf8) ?? ""
            pos += len
            let unmatched = hitData[pos] != 0; pos += 1
            if unmatched { unmatchedIds.insert(key) }
            guard let n = readI32(), n >= 0, n <= 2_000_000, pos + n * 20 <= hitData.count else { return }
            var floats = [Float](repeating: 0, count: n * 5)
            // Packed ids and flags need not align to Float. Copy once into
            // the final aligned storage without allocating a second Data.
            if n > 0 {
                floats.withUnsafeMutableBytes { dst in
                    _ = hitData.copyBytes(to: dst, from: pos..<(pos + n * 20))
                }
            }
            pos += n * 20
            marks[key] = floats
        }
    }

    func pickStar(x: Double, y: Double, limit: Double) -> StarHit? {
        guard let src = source else { return nil }
        let micro = params.manual && params.step == 3 && params.detail?["softFine"] == 1 && params.detail?["softSmall"] == 1 && smallPicker != nil
        var hitTable: Data?
        var best = -Double.infinity
        var chosen = -1
        for (supplement, table) in [(false, pickerData), (true, micro ? smallPicker : nil)] {
            guard let data = table, data.count >= 40 else { continue }
            data.withUnsafeBytes { raw in
            let ptr = raw.baseAddress!
            var p = 20
            while p + 19 < data.count {
                let ix = Int32(littleEndian: ptr.loadUnaligned(fromByteOffset: p, as: Int32.self))
                let dx = Double(ix) / 1000.0 + 0.5 - x
                if abs(dx) <= limit {
                    let iy = Int32(littleEndian: ptr.loadUnaligned(fromByteOffset: p + 4, as: Int32.self))
                    let dy = Double(iy) / 1000.0 + 0.5 - y
                    if abs(dy) <= limit {
                        let r = Double(Int32(littleEndian: ptr.loadUnaligned(fromByteOffset: p + 8, as: Int32.self))) / 1000.0
                        let power = Double(Int32(littleEndian: ptr.loadUnaligned(fromByteOffset: p + 12, as: Int32.self))) / 100.0
                        let trust = Double(Float(bitPattern: UInt32(littleEndian: ptr.loadUnaligned(fromByteOffset: p + 16, as: UInt32.self))))
                        let dist = hypot(dx, dy)
                        let bound = min(limit, max(5.0, 2.2 * r + 4.0))
                        if trust >= 0.28 && dist <= bound && (supplement || power > 1.25) {
                            let val = 0.58 * (1.0 - dist / bound) + 0.19 * trust + 0.14 * min(1.0, log(1.0 + power) / 6.0) + 0.09 * min(1.0, r / 9.0)
                            let score = micro ? 0.25 * val - 0.75 * dist / min(10.0, limit) : val
                            if score > best { best = score; chosen = p; hitTable = data }
                        }
                    }
                }
                p += 20
            }
        }
        }
        guard chosen >= 0, let data = hitTable else { return nil }
        var key = String(data: data.subdata(in: 0..<20), encoding: .ascii) ?? ""
        var cxPx = 0.0, cyPx = 0.0
        data.withUnsafeBytes { raw in
            let ptr = raw.baseAddress!
            for i in 0..<4 {
                let v = Int32(littleEndian: ptr.loadUnaligned(fromByteOffset: chosen + i * 4, as: Int32.self))
                key += ":\(v)"
                if i == 0 { cxPx = Double(v) / 1000.0 + 0.5 }
                if i == 1 { cyPx = Double(v) / 1000.0 + 0.5 }
            }
        }
        return StarHit(key: key, x: cxPx / Double(src.width), y: cyPx / Double(src.height))
    }

    func snapCenter(_ m: LocalMask) {
        guard m.kind != "line", m.anchor == nil, m.sx == nil, let src = source else { return }
        if let hit = pickStar(x: m.cx * Double(src.width), y: m.cy * Double(src.height), limit: min(28, 12 / viewport.uPointScale())) {
            m.cx = hit.x; m.cy = hit.y
        }
    }

    func snapSample(_ m: LocalMask) {
        guard let src = source else { return }
        if let hit = pickStar(x: (m.sx ?? m.cx) * Double(src.width), y: (m.sy ?? m.cy) * Double(src.height), limit: 28) {
            m.anchor = hit.key; m.sx = hit.x; m.sy = hit.y
        }
    }

    func toggleSample() {
        guard let m = activeUPoint(), source != nil else { return }
        if m.anchor != nil || m.sx != nil {
            m.anchor = nil; m.sx = nil; m.sy = nil
        } else {
            snapSample(m)
            if m.anchor == nil {
                selectionHintLabel.stringValue = "附近没有可靠星点，已保留自由位置。"
                return
            }
        }
        if m.source == nil { m.source = "inherit" }
        changedSelection()
    }

    func setManualStar(_ hit: StarHit, action: Int) {
        var m = activeUPoint()
        var act = action
        if m == nil || act == 3 || act == 4 {
            if act == 2 { return }
            let replace = !boostPage && act == 3
            if replace {
                if !legacyMasks && !(activeMasks?.isEmpty ?? true) { return }
                ensureFilter().legacy = true
            }
            guard let created = addUPointAt(kind: "point", cx: hit.x, cy: hit.y) else { return }
            created.polarity = replace ? "replace" : (act == 1 ? "exclude" : "add")
            created.source = "only"; created.anchor = hit.key; created.sx = hit.x; created.sy = hit.y
            created.rx = 0.035; created.ry = 0.035
            m = created; act = 0
        }
        guard let target = m else { return }
        target.source = target.source ?? "inherit"
        var pos = Set(target.include ?? [])
        var neg = Set(target.exclude ?? [])
        pos.remove(hit.key); neg.remove(hit.key)
        if act == 0 { pos.insert(hit.key) }
        if act == 1 { neg.insert(hit.key) }
        target.include = pos.isEmpty ? nil : Array(pos)
        target.exclude = neg.isEmpty ? nil : Array(neg)
        changedSelection()
    }

    func showStarContextMenu(at viewPt: NSPoint, sourcePx: NSPoint) {
        guard !zonePage, isUPointModeActive(), !isBusyIo else { return }
        let limit = min(40.0, max(4.0, 16.0 / viewport.uPointScale()))
        guard let star = pickStar(x: Double(sourcePx.x), y: Double(sourcePx.y), limit: limit) else {
            setProgress(progressBar.doubleValue, message: "附近没有可靠星点，请放大或自由放置控制点。")
            return
        }
        let menu = NSMenu()
        let titles = ["强制加入当前区域", "从当前区域排除", "恢复自动判断", boostPage ? "仅强化这一颗" : "单星替换（兼容）", "新建单星子蒙版"]
        for (i, t) in titles.enumerated() {
            if activeUPoint() == nil && i < 3 { continue }
            if i == 3 && !boostPage && !legacyMasks && !(activeMasks?.isEmpty ?? true) { continue }
            if i == 4 && (boostPage || legacyMasks) { continue }
            let item = NSMenuItem(title: t, action: #selector(starMenuAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (star, i)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: viewPt, in: viewport)
    }

    @objc private func starMenuAction(_ sender: NSMenuItem) {
        if let pair = sender.representedObject as? (StarHit, Int) {
            setManualStar(pair.0, action: pair.1)
        }
    }

    // MARK: - Live Mask (Step 1 60fps Galaxy Mask + Step 2/3 Plan A B&W Mask)

    func readMaskSettings(_ reply: [String: Any]) {
        if let mo = reply["maskOpt"] as? [NSNumber] { resolvedMaskOpt = mo.map { $0.intValue } }
        if let mp = reply["maskPresets"] as? [[NSNumber]] { maskPresets = mp.map { $0.map { $0.intValue } } }
    }

    func readLocalMaskCounts(_ reply: [String: Any]) {
        uPointCounts.removeAll()
        if let arr = reply["localMaskCounts"] as? [[String: Any]] {
            for d in arr {
                if let id = d["id"] as? String, let c = (d["count"] as? NSNumber)?.intValue {
                    uPointCounts[id] = c
                }
            }
        }
    }

    func toggleBwMask() {
        if bwMask {
            closeMaskPreview()
        } else {
            endNative(restore: false); endSoftPreview(); setViewMode(0)
            bwMask = true; bwAll = false
            bwScopeSeg.setSelectedIndex(0, silent: true)
            if zonePage { requestLiveMask() } else { paintStarMask() }
        }
        updateImageVisibility()
    }

    func closeMaskPreview() {
        bwMask = false; bwAll = false; zoneSolo = false
        maskEpoch += 1; maskPending = false; maskTarget = nil
        viewport.maskImage = nil
        grayWidth = 0; grayHeight = 0; grayBytes = Data(); denyBytes = Data()
        btnZoneSolo?.isActive = false
    }

    func endMaskGesture(keepUntilFrame: Bool) {
        maskEpoch += 1; maskPending = false
        if !keepUntilFrame && zoneView && !zoneSolo { closeMaskPreview() }
    }

    func maskFrameAccepted() {
        if bwMask {
            if zonePage { maskPending = true } else { paintStarMask() }
        } else if zoneView && !zoneSolo { closeMaskPreview() }
        if zoneSolo { maskPending = true }
    }

    func isMaskAdjustment(_ owner: String) -> Bool {
        guard maskIsVisible else { return false }
        if owner.hasPrefix("up.") { return true }
        if zoneView {
            for k in Self.levelKeys where owner == "k.\(k)" { return true }
        }
        return false
    }

    func previewEdge() -> Int {
        guard let src = source else { return 1280 }
        let big = Double(max(src.width, src.height)), small = Double(max(1, min(src.width, src.height)))
        return min(1280, Int(sqrt(500_000.0 * big / small)))
    }

    func requestLiveMask() {
        guard maskIsVisible, source != nil, viewport.afterImage != nil, !isBusyIo else { return }
        if bwMask && !zonePage { paintStarMask() }
        maskPending = true
        resumeMaskPreview()
    }

    func resumeMaskPreview() {
        guard maskPending && maskIsVisible && !liveInFlight && !isRendering && !isBusyIo && source != nil else { return }
        liveInFlight = true
        Task { @MainActor [weak self] in await self?.runLiveMaskLoop() }
    }

    private func runLiveMaskLoop() async {
        liveInFlight = true
        let dir = jobDir
        defer {
            if dir == jobDir {
                liveInFlight = false
                if dragOwnerId == nil && !viewport.draggingUPoint { updateActionButtons() }
            }
        }
        while maskPending && maskIsVisible && !isRendering {
            maskPending = false
            let epoch = maskEpoch
            let cmd: [String: Any]
            if bwMask && !zonePage {
                cmd = ["cmd": "liveHits", "settings": params.toWorkerSettings(historyIndex: historyIndex, restoreEntry: false, displayFrame: displayFrame, useGpu: chkUseGpu.isChecked, maskView: maskView)]
            } else {
                let d = params.detail ?? fromQuick()
                var c: [String: Any] = [
                    "cmd": "liveMask", "sky": d["sky"] ?? 0, "skyBase": d["skyBase"] ?? -1,
                    "scope": bwMask || (zoneSolo && !legacyMasks),
                    "solo": zoneSolo || (bwMask && !bwAll), "maxDim": previewEdge()
                ]
                if let aid = uPointActiveId { c["activeId"] = aid }
                if legacyMasks || bwMask || zoneSolo, let zm = params.zoneMasks { c["zoneMasks"] = zm.map { $0.toZoneDict() } }
                for k in Self.levelKeys { c[k] = d[k] ?? 0 }
                cmd = c
            }
            do {
                let reply = try await worker.send(cmd)
                guard dir == jobDir && epoch == maskEpoch && !isRendering && maskIsVisible else { continue }
                if bwMask && !zonePage {
                    if let d = dir { readPicker(dir: d); readRange(reply, dir: d, live: true) }
                    paintStarMask()
                    syncViewportState()
                } else if let d = dir {
                    let ow = (reply["outW"] as? NSNumber)?.intValue ?? 1
                    let oh = (reply["outH"] as? NSNumber)?.intValue ?? 1
                    let raw = try Data(contentsOf: d.appendingPathComponent("live-mask.gray"))
                    viewport.maskImage = ColorManager.makeGrayCGImage(gray: raw, width: ow, height: oh)
                    syncViewportState()
                }
            } catch {
                if dir == jobDir && maskIsVisible && !isRendering {
                    setProgress(progressBar.doubleValue, message: "实时蒙版暂不可用，松手后更新。")
                }
            }
        }
    }

    func paintStarMask() {
        guard bwMask, !zonePage, let src = source, viewport.afterImage != nil, let controls = activeMasks, let active = activeUPoint() else { return }
        let scale = min(1.0, Double(previewEdge()) / Double(max(src.width, src.height)))
        let w = max(1, Int((Double(src.width) * scale).rounded()))
        let h = max(1, Int((Double(src.height) * scale).rounded()))
        if grayWidth != w || grayHeight != h || grayBytes.count != w * h {
            grayWidth = w; grayHeight = h; grayBytes = Data(count: w * h)
        }
        let onlyNegative = bwAll ? !controls.contains(where: { $0.on && $0.polarity != "exclude" }) : (active.on && active.polarity == "exclude")
        grayBytes.withUnsafeMutableBytes { raw in
            let buf = raw.bindMemory(to: UInt8.self)
            let fill: UInt8 = onlyNegative ? 35 : 0
            for i in 0..<(w * h) { buf[i] = fill }
            let visible = controls.filter { $0.on && $0.op > 0 && (bwAll || $0 === active) }
            for m in visible where m.polarity != "exclude" {
                paintGeometry(m, buf: buf, w: w, h: h, sw: Double(src.width), sh: Double(src.height), peak: 72)
            }
            if visible.contains(where: { $0.polarity == "exclude" }) {
                if denyBytes.count != w * h { denyBytes = Data(count: w * h) }
                denyBytes.withUnsafeMutableBytes { storage in
                    let deny = storage.bindMemory(to: UInt8.self)
                    for i in 0..<(w * h) { deny[i] = 0 }
                    for m in visible where m.polarity == "exclude" {
                        paintGeometry(m, buf: deny, w: w, h: h, sw: Double(src.width), sh: Double(src.height), peak: 255)
                    }
                    for i in 0..<(w * h) {
                        buf[i] = UInt8((Int(buf[i]) * (255 - Int(deny[i])) + 127) / 255)
                    }
                }
            }
            let remaining = onlyNegative && bwAll && !legacyMasks
            let rows = remaining ? [active] : visible.filter { !bwAll || $0.polarity != "exclude" }
            for m in rows {
                guard let stars = marks[remaining ? "" : m.id] else { continue }
                var i = 0
                while i + 4 < stars.count {
                    var weight = Double(stars[i + 3])
                    if bwAll && !boostPage && legacyMasks { weight *= exclusionAt(x: stars[i], y: stars[i + 1], controls: controls) }
                    let support = boostPage ? Double(params.detail?["radius"] ?? 22) * 0.155 : max(1.0, Double(legacyMasks ? m.size : (params.detail?["size"] ?? 112)) * 0.021)
                    let px = Int((Double(stars[i]) + 0.5) * Double(w) / Double(src.width))
                    let py = Int((Double(stars[i + 1]) + 0.5) * Double(h) / Double(src.height))
                    let rad = max(1.15, Double(stars[i + 2]) * scale * support * 0.5)
                    stampHit(buf: buf, w: w, h: h, x: px, y: py, radius: rad, weight: weight)
                    i += 5
                }
            }
        }
        viewport.maskImage = ColorManager.makeGrayCGImage(gray: grayBytes, width: w, height: h)
        syncViewportState()
    }

    private func exclusionAt(x: Float, y: Float, controls: [LocalMask]) -> Double {
        var deny = 0.0
        for m in controls where m.on && m.polarity == "exclude" {
            guard let a = marks[m.id] else { continue }
            var lo = 0, hi = a.count / 5
            while lo < hi {
                let mid = (lo + hi) / 2, p = mid * 5
                if a[p] == x && a[p + 1] == y { deny = max(deny, Double(a[p + 3])); break }
                if a[p] < x || (a[p] == x && a[p + 1] < y) { lo = mid + 1 } else { hi = mid }
            }
        }
        return 1.0 - deny
    }

    private func stampHit(buf: UnsafeMutableBufferPointer<UInt8>, w: Int, h: Int, x: Int, y: Int, radius: Double, weight: Double) {
        let peak = (255.0 * uClamp(weight, 0, 1)).rounded()
        guard peak > 0 else { return }
        let pad = Int(ceil(3.0 * radius))
        let fall = -0.5 / (radius * radius)
        let y0 = max(0, y - pad), y1 = min(h - 1, y + pad)
        let x0 = max(0, x - pad), x1 = min(w - 1, x + pad)
        guard y0 <= y1 && x0 <= x1 else { return }
        for j in y0...y1 {
            let dy = Double(j - y)
            for i in x0...x1 {
                let dx = Double(i - x)
                let v = UInt8(min(255, Int(peak * exp(fall * (dx * dx + dy * dy)) + 0.5)))
                let off = j * w + i
                if v > buf[off] { buf[off] = v }
            }
        }
    }

    private func paintGeometry(_ m: LocalMask, buf: UnsafeMutableBufferPointer<UInt8>, w: Int, h: Int, sw: Double, sh: Double, peak: Double) {
        let dx = sw / Double(w), dy = sh / Double(h)
        let unit = min(sw, sh), cx = m.cx * sw, cy = m.cy * sh
        let c = cos(m.angle), s = sin(m.angle)
        let rx = max(1.0, unit * m.rx), ry = max(1.0, unit * m.ry)
        let gap = max(1.0, m.gap * unit), inner = 1.0 - Double(m.df) * 0.01, op = Double(m.op) * 0.01
        let isLine = (m.kind == "line")
        let ex = abs(rx * c) + abs(ry * s), ey = abs(rx * s) + abs(ry * c)
        let x0 = isLine ? 0 : max(0, Int((cx - ex) / dx)), x1 = isLine ? w : min(w, Int(ceil((cx + ex) / dx)))
        let y0 = isLine ? 0 : max(0, Int((cy - ey) / dy)), y1 = isLine ? h : min(h, Int(ceil((cy + ey) / dy)))
        guard x0 < x1 && y0 < y1 else { return }
        for j in y0..<y1 {
            let y = (Double(j) + 0.5) * dy - cy
            for i in x0..<x1 {
                let x = (Double(i) + 0.5) * dx - cx
                let v = -x * s + y * c
                let t: Double
                if isLine {
                    let u = 1.0 + v / gap
                    if u <= 0 { continue }
                    t = min(1.0, u)
                } else {
                    let ax = (x * c + y * s) / rx, ay = v / ry, q = ax * ax + ay * ay
                    if q >= 1 { continue }
                    t = q <= inner * inner ? 1.0 : (1.0 - sqrt(q)) / (1.0 - inner)
                }
                let value = op * t * t * (3.0 - 2.0 * t)
                let p = j * w + i
                let nv = UInt8(min(255, Int(peak * value + 0.5)))
                if nv > buf[p] { buf[p] = nv }
            }
        }
    }

    // MARK: - Native Inspect (100%) & Live Soft Preview

    func refreshViewportTools() {
        let show = isUPointModeActive()
        canvasAddBar.isHidden = !show
        let maskEnabled = show && !(activeMasks?.isEmpty ?? true)
        if (bwMask && !maskEnabled) || (zoneSolo && (!zoneView || activeUPoint() == nil)) { closeMaskPreview() }
        let optics = show && (params.step == 3 || photoMode)
        canvasToolsBar.isHidden = !(maskEnabled || optics)
        softToolsRow.isHidden = !optics
        btnBwMask.isHidden = !maskEnabled
        bwScopeSeg.isHidden = !bwMask
        swLiveSoft.isEnabled = !bwMask
        btnBwMask.isActive = bwMask
        btnCanvasPoint.isEnabled = btnAddPoint.isEnabled && !isBusyIo
        btnCanvasLine.isEnabled = btnAddLine.isEnabled && !isBusyIo
        btnInspectNative.isEnabled = canExport || nativeShown || nativePending
        btnInspectNative.title = nativePending ? "核查中…" : (nativeShown ? "返回全图" : "原像素核查")
        btnInspectNative.isActive = nativeShown
    }

    func syncViewportState() {
        syncRangeDisplay()
        viewport.comparing = comparing
        viewport.activeCompareStage = activeCompareStage
        viewport.maskVisible = maskIsVisible
        viewport.showStarHits = showStarHits
        viewport.uPointModeActive = isUPointModeActive()
        viewport.uPointShowOverlay = uPointShowOverlay
        viewport.uPointAddKind = uPointAddKind
        viewport.activeMasks = activeMasks ?? []
        viewport.activeMaskId = uPointActiveId

        if showStarHits && isUPointModeActive(), let m = activeUPoint() {
            viewport.starMarksValues = marks[m.id] ?? []
            viewport.starMarksLabel = m.name + (unmatchedIds.contains(m.id) ? " · 取样失配" : "") + (isRendering ? " · 更新中" : "")
        } else {
            viewport.starMarksValues = nil
        }
        if bwMask || zoneSolo, let m = activeUPoint(), maskTarget != m.id {
            maskTarget = m.id
            if zoneSolo || zonePage { requestLiveMask() } else { paintStarMask() }
        }
        viewport.needsDisplay = true
    }

    private func nativeRect(focus: Bool) -> [Int] {
        guard let src = source else { return [0, 0, 1, 1] }
        var v = viewport.getVisibleNativeRect()
        var cx = Double(v[0]) + Double(v[2]) * 0.5
        var cy = Double(v[1]) + Double(v[3]) * 0.5
        if let m = activeUPoint() {
            let x = m.cx * Double(src.width), y = m.cy * Double(src.height)
            if focus || (x >= Double(v[0]) && x < Double(v[0] + v[2]) && y >= Double(v[1]) && y < Double(v[1] + v[3])) {
                cx = x; cy = y
            }
        }
        if focus {
            viewport.zoom = Double(divisor)
            viewport.panX = (Double(viewport.bounds.width) * 0.5 - cx).rounded()
            viewport.panY = (Double(viewport.bounds.height - 38) * 0.5 - cy).rounded()
            viewport.needsDisplay = true
            viewport.onTransformChanged?()
            v = viewport.getVisibleNativeRect()
        }
        let w = min(v[2], focus ? 1280 : 768), h = min(v[3], focus ? 900 : 576)
        let x0 = max(v[0], min(v[0] + v[2] - w, Int((cx - Double(w) * 0.5).rounded())))
        let y0 = max(v[1], min(v[1] + v[3] - h, Int((cy - Double(h) * 0.5).rounded())))
        return [x0, y0, w, h]
    }

    func inspectNative() {
        if nativeShown || nativePending { endNative(restore: true); return }
        guard canExport && (params.step == 3 || photoMode) && isUPointModeActive() else { return }
        closeMaskPreview()
        savedZoom = viewport.zoom; savedX = viewport.panX; savedY = viewport.panY; savedMode = viewport.viewMode
        setViewMode(0)
        nativePending = true
        Task { @MainActor [weak self] in await self?.runSoftView(inspect: true) }
    }

    func endNative(restore: Bool) {
        guard nativeShown || nativePending else { return }
        nativeShown = false; nativePending = false
        softToken += 1
        viewport.showLiveCurveOrSoft = false
        nativePairCard.isHidden = true
        refSampleView.image = nil; resSampleView.image = nil
        if restore && viewport.afterImage != nil {
            viewport.zoom = savedZoom; viewport.panX = savedX; viewport.panY = savedY
            setViewMode(savedMode)
            viewport.needsDisplay = true
            viewport.onTransformChanged?()
        }
        refreshViewportTools()
    }

    var softDragActive: Bool {
        !maskIsVisible && (viewport.draggingUPoint || dragOwnerId != nil)
            && source != nil && viewport.afterImage != nil && !isBusyIo && !isRendering && !holdBefore
    }

    func requestSoftPreview() {
        guard softDragActive else { return }
        if liveInFlight { livePending = true; return }
        liveInFlight = true
        Task { @MainActor [weak self] in await self?.runSoftView(inspect: false) }
    }

    func endSoftPreview(keepUntilFrame: Bool = false) {
        softToken += 1; livePending = false
        if softPreview && !keepUntilFrame {
            softPreview = false
            viewport.showLiveCurveOrSoft = false
            viewport.needsDisplay = true
        }
    }

    private func runSoftView(inspect: Bool) async {
        guard let src = source, let dir = jobDir else { return }
        liveInFlight = true; updateActionButtons()
        defer {
            if source === src {
                liveInFlight = false
                let next = livePending && softDragActive
                livePending = false
                updateActionButtons()
                if maskIsVisible { resumeMaskPreview() } else if next { requestSoftPreview() }
            }
        }
        repeat {
            livePending = false
            let token = softToken
            if isRendering || source !== src || (inspect ? !nativePending : !softDragActive) { break }
            let local = liveSoftEnabled && params.manual && (params.step == 3 || photoMode)
            let rect = inspect || local ? nativeRect(focus: inspect) : viewport.getVisibleNativeRect()
            var req: [String: Any] = ["cmd": inspect ? "inspect" : "draft", "rect": rect, "compare": inspect, "raw": false]
            if !inspect {
                var settings = params.clone().toWorkerSettings(historyIndex: historyIndex, restoreEntry: false, displayFrame: displayFrame, useGpu: chkUseGpu.isChecked, maskView: maskView)
                settings["localRange"] = viewport.localRange
                req["settings"] = settings
            }
            do {
                let reply = try await worker.send(req)
                let width = (reply["outW"] as? NSNumber)?.intValue ?? rect[2]
                let height = (reply["outH"] as? NSNumber)?.intValue ?? rect[3]
                let bounds = ["x", "y", "w", "h"].enumerated().map { i, k in (reply[k] as? NSNumber)?.intValue ?? rect[i] }
                guard token == softToken && source === src && !isRendering else { continue }
                let afterImg = try await Task.detached {
                    try ColorManager.displayCGImage(dir: dir, filename: inspect ? "inspect.rgb" : "live.rgb", source: src, width: width, height: height)
                }.value
                var refImg: CGImage? = nil
                if inspect {
                    refImg = try await Task.detached {
                        try ColorManager.displayCGImage(dir: dir, filename: "reference.rgb", source: src, width: rect[2], height: rect[3])
                    }.value
                }
                guard token == softToken && source === src && !isRendering else { continue }
                if !inspect {
                    if !softDragActive { break }
                    readRange(reply, dir: dir, live: true)
                    softPreview = true
                    dragHintLabel.stringValue = rangeDragHint ?? (local ? "局部预览  ·  松开精算" : "实时预览  ·  松开精算")
                }
                viewport.liveRectNative = CGRect(x: bounds[0], y: bounds[1], width: bounds[2], height: bounds[3])
                viewport.liveImage = afterImg
                viewport.showLiveCurveOrSoft = true
                if inspect {
                    nativeShown = true; nativePending = false
                    let m = activeUPoint()
                    let cx = m == nil ? Double(rect[2]) * 0.5 : m!.cx * Double(src.width) - Double(rect[0])
                    let cy = m == nil ? Double(rect[3]) * 0.5 : m!.cy * Double(src.height) - Double(rect[1])
                    let cw = min(rect[2], 264), ch = min(rect[3], 192)
                    let rx = max(0, min(rect[2] - cw, Int(cx) - cw / 2))
                    let ry = max(0, min(rect[3] - ch, Int(cy) - ch / 2))
                    let crop = CGRect(x: rx, y: ry, width: cw, height: ch)
                    if let rImg = refImg, let c1 = ColorManager.cropCGImage(rImg, rect: crop) {
                        refSampleView.image = NSImage(cgImage: c1, size: NSSize(width: cw, height: ch))
                    }
                    if let c2 = ColorManager.cropCGImage(afterImg, rect: crop) {
                        resSampleView.image = NSImage(cgImage: c2, size: NSSize(width: cw, height: ch))
                    }
                    nativePairCard.isHidden = false
                }
                syncViewportState()
            } catch {
                if source === src && !isRendering {
                    if inspect { endNative(restore: true) }
                    setProgress(progressBar.doubleValue, message: "局部预览暂不可用 · \(error.localizedDescription)")
                }
            }
        } while livePending && !inspect
    }

    // MARK: - Photoshop Return & In-place Update

    func sendToPhotoshop() {
        guard let src = source else { return }
        beginWriteToPhotoshop(newDoc: !src.fromPhotoshop)
    }

    func beginWriteToPhotoshop(newDoc: Bool) {
        guard canExport else { return }
        if newDoc { writePhotoshopResult(action: "new"); return }
        guard source?.fromPhotoshop == true, let dir = jobDir else { return }
        if photoMode { writePhotoshopResult(action: "photo-write"); return }
        if !FileManager.default.fileExists(atPath: dir.appendingPathComponent("ps-link.json").path) {
            writePhotoshopResult(action: "write")
            return
        }
        showResultChoicesSheet(warning: nil)
    }

    func prepareOutput(kind: String, update: Bool) async throws {
        guard let dir = jobDir else { return }
        let key = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let cancelFile = dir.appendingPathComponent("cancel-\(key)")
        let monitor = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        monitor.schedule(deadline: .now() + .milliseconds(80), repeating: .milliseconds(80))
        monitor.setEventHandler { [weak self] in
            if self?.ioCancelled == true {
                try? "cancel".write(to: cancelFile, atomically: true, encoding: .utf8)
            }
        }
        monitor.resume()
        defer {
            monitor.cancel()
            try? FileManager.default.removeItem(at: cancelFile)
        }
        if ioCancelled { throw CancellationError() }
        _ = try await worker.send(["cmd": kind, "track": kind == "ps", "update": update, "cancelId": key])
        if ioCancelled { throw CancellationError() }
    }

    func writePhotoshopResult(action: String) {
        guard canExport, (action == "new" || source?.fromPhotoshop == true), let dir = jobDir else { return }
        isBusyIo = true; ioCancelled = false; updateActionButtons()
        setProgress(5, message: photoMode ? "正在准备照片合成结果…" : "正在准备 Photoshop 分层数据…")
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                try await self.prepareOutput(kind: "ps", update: action == "update")
                let res = try await self.ps.runAction(
                    jobDir: dir, action: action,
                    isCancelled: { self.ioCancelFlag.value },
                    onStatus: { self.setProgress(self.progressBar.doubleValue, message: $0) },
                    onProgress: { pct in
                        let status = action == "new" ? "正在写入新建 Photoshop 文档" : (pct <= 20 ? "正在核验 Photoshop 原始图层" : (action == "update" ? "正在核验并更新柔焦层" : "正在向 Photoshop 写回分层结果"))
                        self.setProgress(max(15, min(99, 15 + Double(pct) * 0.84)), message: "\(status)… (\(pct)%)")
                    }
                )
                if action == "new" && self.photoMode { self.setProgress(100, message: "已在 Photoshop 中新建 16 位文档并写入照片合成结果。") }
                else if action == "photo-write" { self.setProgress(100, message: "通用柔焦已写入 Photoshop 新图层。") }
                else if action == "update" {
                    let n = (res["updated"] as? NSNumber)?.intValue ?? 0
                    let kept = (res["kept"] as? NSNumber)?.intValue ?? 0
                    self.setProgress(100, message: n == 0 ? "图层像素和混合模式均未变化，未重复写入。" : "已更新 \(n) 个图层，保留 \(kept) 个未变的柔焦或保色层。可一次撤销。")
                } else {
                    self.setProgress(100, message: action == "new" ? "已创建 16 位分层文档。选中结果组重新读取，可继续调整。" : "已分层返回原 Photoshop 文档。再次返回可更新柔焦，或另建结果组。")
                }
            } catch let err as ReeditError {
                self.setProgress(0, message: "未更新原结果组。")
                self.showResultChoicesSheet(warning: err.message)
            } catch is CancellationError {
                self.setProgress(0, message: "已取消返回 Photoshop。")
            } catch {
                self.setProgress(0, message: "返回 Photoshop 失败。")
                self.showNotice(title: "返回 Photoshop 失败", message: error.localizedDescription)
            }
            self.isBusyIo = false; self.updateActionButtons()
        }
    }

    // MARK: - Modal Overlay Sheets (Dark Obsidian Cards)

    func showSheet(title: String, body: NSStackView, width: CGFloat = 540) {
        closeSheet()
        guard let content = window?.contentView else { return }
        let backdrop = NSView()
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
        backdrop.translatesAutoresizingMaskIntoConstraints = false

        let card = DarkCardView(bg: Theme.mod, border: Theme.lineHi, radius: 16)
        card.translatesAutoresizingMaskIntoConstraints = false
        let wrap = makeVStack(spacing: 12, alignment: .leading)
        wrap.addArrangedSubview(makeLabel(title, size: 15.5, weight: .semibold, color: Theme.porcelain))
        wrap.addArrangedSubview(body)
        card.addSubview(wrap)
        backdrop.addSubview(card)
        content.addSubview(backdrop)

        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: content.topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            backdrop.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            card.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: backdrop.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: width),
            wrap.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            wrap.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
            wrap.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            wrap.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
            body.widthAnchor.constraint(equalTo: wrap.widthAnchor)
        ])
        sheetBackdrop = backdrop
    }

    func closeSheet() {
        sheetBackdrop?.removeFromSuperview()
        sheetBackdrop = nil
    }

    func showNotice(title: String, message: String) {
        let body = makeVStack(spacing: 14, alignment: .leading)
        let msg = makeWrappingLabel(message, size: 12.5, color: Theme.text)
        body.addArrangedSubview(msg)
        msg.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        let btnRow = makeHStack(spacing: 8, alignment: .centerY)
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let ok = DarkButton("确定", style: .primary) { [weak self] in self?.closeSheet() }
        btnRow.addArrangedSubview(sp); btnRow.addArrangedSubview(ok)
        body.addArrangedSubview(btnRow)
        btnRow.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        showSheet(title: title, body: body, width: 460)
    }

    func promptOpenTiffPair() {
        let body = makeVStack(spacing: 10, alignment: .leading)
        let tf1 = makeDarkTextField(placeholder: "选择有星原图或黑底星点层 TIFF…")
        let tf2 = makeDarkTextField(placeholder: "选择去星背景 TIFF…")

        func fileRow(_ lbl: String, _ tf: NSTextField) -> NSView {
            let row = makeHStack(spacing: 8, alignment: .centerY)
            let l = makeLabel(lbl, size: 12, color: Theme.text)
            l.translatesAutoresizingMaskIntoConstraints = false
            l.widthAnchor.constraint(equalToConstant: 126).isActive = true
            let browse = DarkButton("浏览…", style: .secondary, fontSize: 11.5) {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = allowedTypes(["tif", "tiff", "png"])
                if panel.runModal() == .OK, let url = panel.url { tf.stringValue = url.path }
            }
            row.addArrangedSubview(l); row.addArrangedSubview(tf); row.addArrangedSubview(browse)
            return row
        }

        let r1 = fileRow("有星原图 / 星点层：", tf1)
        let r2 = fileRow("去星背景 TIFF：", tf2)
        let cbStars = DarkCheckbox("第一张是「独立黑底星点层」（不勾则为「有星原图」）", checked: false)
        let cbScreen = DarkCheckbox("独立星点层使用滤色（Screen）合成（默认线性减淡）", checked: false)
        cbScreen.isEnabled = false
        cbStars.onChanged = { on in
            cbScreen.isEnabled = on
            if !on { cbScreen.isChecked = false }
        }
        let errLbl = makeLabel("", size: 11.5, color: Theme.dangerFg)
        errLbl.isHidden = true

        let btnRow = makeHStack(spacing: 8, alignment: .centerY)
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bCancel = DarkButton("取消", style: .secondary) { [weak self] in self?.closeSheet() }
        let bOk = DarkButton("载入并处理", style: .primary) { [weak self] in
            let p1 = tf1.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let p2 = tf2.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard FileManager.default.fileExists(atPath: p1), FileManager.default.fileExists(atPath: p2) else {
                errLbl.stringValue = "请先选择两张有效的 TIFF 图像。"
                errLbl.isHidden = false
                return
            }
            self?.closeSheet()
            self?.beginLoadTiffPair(firstPath: p1, bgPath: p2, firstIsStars: cbStars.isChecked, screenMode: cbScreen.isChecked)
        }
        btnRow.addArrangedSubview(sp); btnRow.addArrangedSubview(bCancel); btnRow.addArrangedSubview(bOk)

        for v in [r1, r2, cbStars, cbScreen, errLbl, btnRow] as [NSView] {
            body.addArrangedSubview(v)
            v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        showSheet(title: "打开双 TIFF 图像", body: body, width: 560)
    }

    func showResultChoicesSheet(warning: String?) {
        let body = makeVStack(spacing: 10, alignment: .leading)
        if let w = warning { body.addArrangedSubview(makeWrappingLabel(w, size: 12, color: Theme.dangerFg)) }
        body.addArrangedSubview(makeWrappingLabel(warning == nil
            ? "更新时会检查原始图层和结果组，只改动有变化的柔焦或保色层。保留手刷蒙版、用户调整、显隐和层序。"
            : "可以将当前配方输出到独立结果组。写入前仍会核验原始图层。", size: 12, color: Theme.muted))
        body.addArrangedSubview(makeWrappingLabel("新建结果组会保留原组。返回 Photoshop 后，用 ⌘Z 可一次撤销本次写入。", size: 12, color: Theme.muted))

        let btnRow = makeHStack(spacing: 8, alignment: .centerY)
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        btnRow.addArrangedSubview(sp)
        btnRow.addArrangedSubview(DarkButton("取消", style: .secondary) { [weak self] in self?.closeSheet() })
        btnRow.addArrangedSubview(DarkButton("新建结果组", style: warning != nil ? .primary : .secondary) { [weak self] in
            self?.closeSheet(); self?.writePhotoshopResult(action: "write")
        })
        if warning == nil {
            btnRow.addArrangedSubview(DarkButton("更新柔焦", style: .primary) { [weak self] in
                self?.closeSheet(); self?.writePhotoshopResult(action: "update")
            })
        }
        body.addArrangedSubview(btnRow)
        for v in body.arrangedSubviews { v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true }
        showSheet(title: warning == nil ? "返回 Photoshop" : "未更新原结果组", body: body, width: 500)
    }

    func showPerformanceSheet() {
        let body = makeVStack(spacing: 10, alignment: .leading)
        let envLow = ProcessInfo.processInfo.environment["STARSOFT_LOW_MEMORY"] == "1"
        let chkLow = DarkCheckbox("优先节省内存", checked: AppPaths.preferLowMemory)
        if envLow { chkLow.isChecked = true; chkLow.isEnabled = false }
        body.addArrangedSubview(chkLow)
        body.addArrangedSubview(makeWrappingLabel("默认按内存和图像大小自动选择。勾选后始终分块处理，扫星最多用两个线程，降低预览分辨率。导出仍使用原尺寸。", size: 11.5, color: Theme.muted))

        let envScratch = ProcessInfo.processInfo.environment["STARSOFT_SCRATCH"] ?? ""
        let tf = makeDarkTextField(placeholder: "留空使用默认目录")
        if !envScratch.isEmpty { tf.stringValue = envScratch; tf.isEditable = false }
        else if let saved = try? String(contentsOf: AppPaths.scratchConfigFile, encoding: .utf8) {
            tf.stringValue = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let dirHdr = makeHStack(spacing: 6, alignment: .centerY)
        dirHdr.addArrangedSubview(makeLabel("临时目录 · 留空使用默认目录", size: 12, color: Theme.text))
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        dirHdr.addArrangedSubview(sp)
        let btnPick = DarkButton("选择文件夹…", style: .secondary, fontSize: 11) {
            let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true
            if p.runModal() == .OK, let u = p.url { tf.stringValue = u.path }
        }
        btnPick.isEnabled = tf.isEditable
        let btnClear = DarkButton("恢复默认", style: .secondary, fontSize: 11) { tf.stringValue = "" }
        btnClear.isEnabled = tf.isEditable
        dirHdr.addArrangedSubview(btnPick); dirHdr.addArrangedSubview(btnClear)
        body.addArrangedSubview(dirHdr)
        body.addArrangedSubview(tf)

        let diskLbl = makeLabel("", size: 11.5, color: Theme.muted)
        let targetPath = tf.stringValue.isEmpty ? AppPaths.dataRoot.path : tf.stringValue
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: targetPath),
           let free = attrs[.systemFreeSize] as? NSNumber {
            diskLbl.stringValue = String(format: "当前卷可用空间：%.1f GB", free.doubleValue / 1_073_741_824.0)
        }
        body.addArrangedSubview(diskLbl)
        body.addArrangedSubview(makeWrappingLabel("临时目录会存放原图分块。建议使用本机 SSD，300 MP 分层输出建议预留 20 GB。设置从下次打开图像起生效。", size: 11.5, color: Theme.muted))

        let btnRow = makeHStack(spacing: 8, alignment: .centerY)
        let profile = "https://github.com/X2Ming"
        btnRow.addArrangedSubview(makeLabel("© 2026 X_ming", size: 11, color: Theme.muted))
        let authorLink = DarkButton("github.com/X2Ming ↗", style: .ghost, fontSize: 11) {
            if let url = URL(string: profile) { NSWorkspace.shared.open(url) }
        }
        authorLink.toolTip = profile
        btnRow.addArrangedSubview(authorLink)
        let bsp = NSView(); bsp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        btnRow.addArrangedSubview(bsp)
        btnRow.addArrangedSubview(DarkButton("取消", style: .secondary) { [weak self] in self?.closeSheet() })
        btnRow.addArrangedSubview(DarkButton("保存", style: .primary) { [weak self] in
            let root = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                try FileManager.default.createDirectory(at: AppPaths.dataRoot, withIntermediateDirectories: true)
                if tf.isEditable {
                    if !root.isEmpty {
                        guard root.hasPrefix("/") else { throw StarSoftError("请输入本地文件夹的完整路径。") }
                        let testDir = URL(fileURLWithPath: root).appendingPathComponent("MingStarSoftDesktop/jobs", isDirectory: true)
                        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)
                    }
                    try root.write(to: AppPaths.scratchConfigFile, atomically: true, encoding: .utf8)
                }
                if chkLow.isEnabled { AppPaths.preferLowMemory = chkLow.isChecked }
                AppPaths.refreshRoots()
                self?.closeSheet()
            } catch {
                diskLbl.textColor = Theme.dangerFg
                diskLbl.stringValue = error.localizedDescription
            }
        })
        body.addArrangedSubview(btnRow)
        for v in body.arrangedSubviews { v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true }
        showSheet(title: "性能与临时目录", body: body, width: 540)
    }

    // MARK: - Personal Presets Sheet (Cmd+Shift+P)

    func showPersonalPresets(message: String = "") {
        guard canExport else { return }
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let res = try await self.presetCommand(["op": "list"])
                guard self.source != nil && !self.closeAfterIo else { return }
                let rows = (res["items"] as? [[String: Any]]) ?? []
                let ignored = (res["ignored"] as? NSNumber)?.intValue ?? 0
                var msg = message
                if ignored > 0 { msg += "  已跳过 \(ignored) 份损坏或版本不支持的预设。" }
                self.buildPersonalPresetsSheet(rows: rows, message: msg)
            } catch {
                self.showNotice(title: "预设加载失败", message: error.localizedDescription)
            }
        }
    }

    private func presetCommand(_ fields: [String: Any]) async throws -> [String: Any] {
        guard canExport else { throw StarSoftError("请等待预览完成。") }
        isBusyIo = true; updateActionButtons()
        defer { isBusyIo = false; updateActionButtons() }
        var req = fields; req["cmd"] = "preset"
        return try await worker.send(req)
    }

    private func buildPersonalPresetsSheet(rows: [[String: Any]], message: String) {
        let body = makeVStack(spacing: 10, alignment: .leading)
        let nameField = makeDarkTextField(placeholder: "预设名称")
        nameField.stringValue = "我的预设 \(rows.count + 1)"

        let statusLbl = makeWrappingLabel(message, size: 11.5, color: Theme.muted)
        let scopeSeg = SegmentedPillControl(items: ["全局与局部", "仅全局", "仅局部"], selected: presetScope == "local" ? 2 : (presetScope == "global" ? 1 : 0), height: 28, fontSize: 12, radius: 10, inset: 3)
        scopeSeg.translatesAutoresizingMaskIntoConstraints = false
        let posRow = makeSwitchRow(title: "携带位置、取样与手选星点")
        let noteLbl = makeWrappingLabel("", size: 11.5, color: Theme.muted)

        func updateHint() {
            posRow.container.isHidden = (presetScope == "global")
            if presetScope == "global" {
                noteLbl.stringValue = "保存全局配方，应用后保留目标工程的局部区域。"
            } else if posRow.toggle.isOn {
                noteLbl.stringValue = "同一素材保留点线、分组和取样。跨图先确认，迁移后停用并清除旧星点。"
            } else {
                noteLbl.stringValue = "只带参数。同一步内按点、线分别顺序匹配。没有对应位置时先创建停用区域。"
            }
        }
        scopeSeg.onSelectionChanged = { [weak self] i in
            self?.presetScope = (i == 1 ? "global" : (i == 2 ? "local" : "both"))
            updateHint()
        }
        posRow.toggle.onToggled = { _ in updateHint() }
        updateHint()

        let topRow = makeHStack(spacing: 8, alignment: .centerY)
        let saveBtn = DarkButton("保存当前", style: .primary) { [weak self] in
            guard let self = self else { return }
            let nm = nameField.stringValue
            let pos = posRow.toggle.isOn
            Task { @MainActor in
                do {
                    let r = try await self.presetCommand(["op": "save", "name": nm, "positions": pos, "scope": self.presetScope])
                    if r["item"] != nil { self.showPersonalPresets(message: "已保存「\(nm.trimmingCharacters(in: .whitespaces))」。") }
                } catch { statusLbl.stringValue = error.localizedDescription; statusLbl.textColor = Theme.dangerFg }
            }
        }
        topRow.addArrangedSubview(nameField); topRow.addArrangedSubview(saveBtn)
        body.addArrangedSubview(topRow)
        body.addArrangedSubview(scopeSeg)
        body.addArrangedSubview(posRow.container)
        body.addArrangedSubview(noteLbl)

        let listScroll = NSScrollView()
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.heightAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
        let doc = FlippedView(); doc.translatesAutoresizingMaskIntoConstraints = false
        let listStack = makeVStack(spacing: 6, alignment: .leading)
        if rows.isEmpty {
            listStack.addArrangedSubview(makeLabel("暂无个人预设。保存后可在其他照片中使用。", size: 12, color: Theme.muted))
        } else {
            for item in rows {
                let row = makeHStack(spacing: 8, alignment: .centerY)
                let col = makeVStack(spacing: 2, alignment: .leading)
                let nm = item["name"] as? String ?? ""
                col.addArrangedSubview(makeLabel(nm, size: 12.5, weight: .semibold, color: Theme.text))
                col.addArrangedSubview(makeLabel(presetLabel(item), size: 11, color: Theme.muted))
                let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
                let useBtn = DarkButton("应用", style: .secondary, fontSize: 11.5) { [weak self] in self?.confirmPersonalPreset(item) }
                let delBtn = DarkButton("删除", style: .secondary, fontSize: 11.5) { [weak self] in self?.usePersonalPreset(item, remove: true) }
                row.addArrangedSubview(col); row.addArrangedSubview(sp); row.addArrangedSubview(useBtn); row.addArrangedSubview(delBtn)
                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
        }
        doc.addSubview(listStack)
        listScroll.documentView = doc
        NSLayoutConstraint.activate([
            listStack.topAnchor.constraint(equalTo: doc.topAnchor),
            listStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            listStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            doc.widthAnchor.constraint(equalTo: listScroll.contentView.widthAnchor)
        ])
        body.addArrangedSubview(listScroll)

        let foot = makeHStack(spacing: 8, alignment: .centerY)
        foot.addArrangedSubview(statusLbl)
        let fsp = NSView(); fsp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        foot.addArrangedSubview(fsp)
        foot.addArrangedSubview(DarkButton("完成", style: .secondary) { [weak self] in self?.closeSheet() })
        body.addArrangedSubview(foot)

        for v in body.arrangedSubviews { v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true }
        showSheet(title: "个人预设", body: body, width: 540)
    }

    private func presetLabel(_ item: [String: Any]) -> String {
        let sc = item["scope"] as? String ?? "both"
        let desc = sc == "global" ? "仅全局" : (sc == "local" ? "仅局部" : "全局与局部")
        let pos = ((item["positions"] as? NSNumber)?.boolValue ?? false) ? "带位置" : "仅参数"
        let same = ((item["same"] as? NSNumber)?.boolValue ?? false) ? "同一素材" : "不同素材"
        let cnt = (item["count"] as? NSNumber)?.intValue ?? 0
        let w = (item["w"] as? NSNumber)?.intValue ?? 0
        let h = (item["h"] as? NSNumber)?.intValue ?? 0
        return "\(desc)  ·  \(pos)  ·  \(cnt) 个区域  ·  \(w)×\(h)  ·  \(same)"
    }

    private func confirmPersonalPreset(_ item: [String: Any]) {
        guard let src = source else { return }
        let positions = (item["positions"] as? NSNumber)?.boolValue ?? false
        let different = !((item["same"] as? NSNumber)?.boolValue ?? false)
        var msg = "\(presetLabel(item))\n当前画幅 \(src.width)×\(src.height)。"
        if positions {
            msg += different
                ? "\n来源与当前图像不同。将按画幅比例迁移两步的点线，并替换现有局部区域。全部迁移区域保持停用，旧取样和手选星已清除。"
                : "\n将恢复这张图像上保存的点线位置、取样和手选，替换当前两步的局部区域。"
        } else if (item["scope"] as? String) != "global" {
            msg += "\n按类型顺序匹配现有控制点和线，保留目标位置与手选。新增区域先停用，待定位后再开启。"
        } else {
            msg += "\n保留当前局部区域。"
        }
        msg += "\n可用 ⌘Z 撤销。"
        let body = makeVStack(spacing: 12, alignment: .leading)
        body.addArrangedSubview(makeWrappingLabel(msg, size: 12, color: Theme.muted))
        let row = makeHStack(spacing: 8, alignment: .centerY)
        let sp = NSView(); sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(sp)
        row.addArrangedSubview(DarkButton("取消", style: .secondary) { [weak self] in self?.showPersonalPresets() })
        row.addArrangedSubview(DarkButton(positions && different ? "迁移并停用" : "应用", style: .primary) { [weak self] in
            self?.usePersonalPreset(item, remove: false)
        })
        body.addArrangedSubview(row)
        for v in body.arrangedSubviews { v.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true }
        showSheet(title: "应用「\(item["name"] as? String ?? "")」", body: body, width: 500)
    }

    private func usePersonalPreset(_ item: [String: Any], remove: Bool) {
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let r = try await self.presetCommand([
                    "op": remove ? "delete" : "apply",
                    "id": item["id"] ?? "",
                    "revision": item["revision"] ?? "",
                    "confirm": true,
                    "detail": self.params.detail ?? self.fromQuick()
                ])
                if self.closeAfterIo { return }
                if remove { self.showPersonalPresets(message: "已删除预设。"); return }
                guard let settingsDict = r["settings"] as? [String: Any] else {
                    throw StarSoftError("请重新选择预设。")
                }
                let p = RenderParams.fromDict(settingsDict)
                self.closeSheet()
                self.endNative(restore: false)
                self.scopeChoice = [nil, nil, nil, nil]
                self.uPointActiveId = nil
                self.restoreAdjustment(p, index: -1, render: true)
                let disabled = (r["disabled"] as? NSNumber)?.intValue ?? 0
                if disabled > 0 {
                    self.showNotice(title: "预设已载入", message: "有 \(disabled) 个区域尚未启用，请核对位置和手选星点。")
                }
            } catch {
                self.showNotice(title: "无法使用预设", message: error.localizedDescription)
            }
        }
    }

    private func makeDarkTextField(placeholder: String) -> NSTextField {
        let tf = NSTextField()
        tf.placeholderString = placeholder
        tf.font = Theme.uiFont(12)
        tf.textColor = Theme.porcelain
        tf.backgroundColor = Theme.track
        tf.drawsBackground = true
        tf.isBezeled = true
        tf.bezelStyle = .roundedBezel
        tf.translatesAutoresizingMaskIntoConstraints = false
        return tf
    }
}

private final class MaskRowTap: NSClickGestureRecognizer {
    let maskId: String
    init(id: String, target: AnyObject?, action: Selector?) {
        self.maskId = id
        super.init(target: target, action: action)
    }
    required init?(coder: NSCoder) { fatalError() }
}
