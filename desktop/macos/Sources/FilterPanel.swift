// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

// Filter commands use row ids: rebuilding a row or undoing an edit may
// replace the entire RenderParams snapshot while a menu is open.
final class FilterPanel: DarkCardView {
    private weak var owner: MainWindowController?
    private let list = makeVStack(spacing: 3)
    private let gentle = DarkButton("＋ 细星轻柔", style: .secondary, fontSize: 11)
    private let opacityRow = ValueSliderRow(label: "滤镜不透明度", min: 0, max: 100, value: 100, unit: "%")
    private var lastKeys: [String] = []

    init(owner: MainWindowController) {
        self.owner = owner
        super.init()
        translatesAutoresizingMaskIntoConstraints = false
        let root = makeVStack(spacing: 6)
        let header = makeHStack()
        let title = makeLabel("滤镜", size: 12.5, weight: .semibold)
        let plus = DarkButton("＋ 添加滤镜", style: .secondary, fontSize: 11) { [weak owner] in
            owner?.addFilter(copyMasks: false)
        }
        plus.toolTip = "沿用本行参数，新滤镜从全图开始"
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)
        gentle.onClick = { [weak owner] in owner?.addGentleFilter() }
        gentle.toolTip = "追加独立轻柔层，包含极细星，自动补足前面柔焦滤镜的未选部分。"
        for item in [title, gentle, plus] as [NSView] { header.addArrangedSubview(item) }
        for v in [header, list, opacityRow] as [NSView] {
            root.addArrangedSubview(v)
            v.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9)
        ])
        opacityRow.onDragStart = { [weak owner] in owner?.beginAdjustment("filter.opacity") }
        opacityRow.onIntChanged = { [weak owner] v in
            guard let owner, !owner.suppressSlider else { return }
            let layer = owner.ensureFilter()
            if layer.opacity != v { layer.opacity = v; owner.parametersChanged() }
        }
        opacityRow.onDragEnd = { [weak owner] in owner?.endAdjustment("filter.opacity") }
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        guard let owner, owner.params.manual, owner.params.detail != nil else { return }
        gentle.isHidden = owner.photoMode || owner.params.step != 3
        owner.params.captureFilters()
        let rows = owner.stepFilters.isEmpty ? [owner.initialFilter()] : owner.stepFilters
        opacityRow.intValue = rows.first(where: { $0.selected })?.opacity ?? 100
        let keys = rows.map { "\($0.id)|\($0.name)|\($0.selected)|\($0.on)|\($0.rangeLabel)|\($0.detail["pfStyle"] ?? -1)" }
        guard lastKeys != keys else { return }
        lastKeys = keys
        for old in list.arrangedSubviews { list.removeArrangedSubview(old); old.removeFromSuperview() }
        for row in rows {
            let id = row.id
            let bar = makeHStack(spacing: 5)
            bar.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 10)
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 8
            bar.layer?.backgroundColor = (row.selected ? Theme.filterHighlight : NSColor.clear).cgColor
            let toggle = SquishToggle(width: 32, height: 18, isOn: row.on)
            toggle.onToggled = { [weak owner] value in
                guard let owner else { return }
                _ = owner.ensureFilter()
                guard let target = owner.stepFilters.first(where: { $0.id == id }) else { return }
                target.on = value
                owner.filterPanel.refresh()
                owner.parametersChanged()
            }
            var shown = row.name
            if owner.photoMode, row.name.hasPrefix("通用柔焦 "), let style = row.detail["pfStyle"], RenderParams.looks.indices.contains(style) {
                shown = RenderParams.looks[style] + "  " + String(row.name.dropFirst(5))
            }
            let shortName = shown.count > 10 ? String(shown.prefix(9)) + "…" : shown
            let button = DarkButton(shortName, style: .filterRow, fontSize: 12.5)
            button.trailingTitle = row.rangeLabel
            button.isActive = row.selected
            button.setContentHuggingPriority(.defaultLow, for: .horizontal)
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            button.toolTip = row.name + " · 从上到下依次处理"
            button.onClick = { [weak owner] in owner?.selectFilter(id) }
            let more = DarkButton("•••", style: .ghost, fontSize: 10.5)
            more.horizontalPad = 5
            more.onClick = { [weak self, weak more] in
                if let more { self?.showActions(id: id, button: more) }
            }
            for v in [button, more, toggle] as [NSView] { bar.addArrangedSubview(v) }
            button.heightAnchor.constraint(equalToConstant: 38).isActive = true
            list.addArrangedSubview(bar)
            bar.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
    }

    private func showActions(id: String, button: DarkButton) {
        guard let owner else { return }
        _ = owner.ensureFilter()
        let rows = owner.stepFilters
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (i, title) in ["重命名", "复制滤镜和子蒙版", "上移", "下移", "删除滤镜"].enumerated() {
            let item = NSMenuItem(title: title, action: #selector(action(_:)), keyEquivalent: "")
            item.representedObject = id
            item.tag = i
            item.target = self
            item.isEnabled = i == 2 ? index > 0 : (i == 3 ? index + 1 < rows.count : i != 4 || rows.count > 1)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: button)
    }

    @objc private func action(_ sender: NSMenuItem) {
        guard let owner, let id = sender.representedObject as? String,
              let f = owner.stepFilters.first(where: { $0.id == id }) else { return }
        switch sender.tag {
        case 0:
            guard let window else { return }
            let alert = NSAlert()
            alert.messageText = "重命名滤镜"
            alert.addButton(withTitle: "确定"); alert.addButton(withTitle: "取消")
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 275, height: 25))
            field.stringValue = f.name
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            alert.beginSheetModal(for: window) { [weak owner] reply in
                guard reply == .alertFirstButtonReturn, let owner,
                      let current = owner.stepFilters.first(where: { $0.id == id }) else { return }
                let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name != current.name else { return }
                current.name = String(name.prefix(48))
                owner.filterPanel.refresh(); owner.parametersChanged()
            }
        case 1: owner.addFilter(copyMasks: true, source: f)
        case 2: owner.moveFilter(f, by: -1)
        case 3: owner.moveFilter(f, by: 1)
        case 4: owner.deleteFilter(f)
        default: break
        }
    }
}

extension MainWindowController {
    var stepFilters: [FilterLayer] { params.filters.filter { $0.step == params.step } }
    var legacyMasks: Bool { params.current(params.step)?.legacy ?? !(activeMasks?.isEmpty ?? true) }

    func initialFilter() -> FilterLayer {
        let step = params.step
        let names = ["", "分区缩星", "亮星强化", "光学柔焦"]
        let keys: [String] = photoMode ? spec.controls.keys.filter { $0.hasPrefix("pf") } : (spec.filterKeys?[step] ?? belongs.compactMap { $0.value == step ? $0.key : nil })
        var detail: [String: Int] = [:]
        for k in keys { detail[k] = params.detail?[k] ?? spec.controls[k]?[2] }
        let row = FilterLayer(step: step, id: "base-\(step)", name: (photoMode ? "通用柔焦" : names[step]) + " 1", detail: detail)
        row.legacy = !(activeMasks?.isEmpty ?? true)
        row.masks = activeMasks
        if step == 1 { row.inCurve = params.inCurve; row.outCurve = params.outCurve }
        return row
    }

    @discardableResult
    func ensureFilter() -> FilterLayer {
        if let f = params.current(params.step) { return f }
        let f = initialFilter()
        params.filters.append(f)
        return f
    }

    private func focusFilter(_ layer: FilterLayer, local: Bool) {
        closeMaskPreview()
        params.focus(layer)
        uPointActiveId = layer.masks?.first?.id
        uPointAddKind = nil; showStarHits = false; uPointCounts.removeAll()
        scopeChoice[params.step] = local
        maskView = 0
        refreshControls()
        parametersChanged()
    }

    func selectFilter(_ id: String) {
        guard let row = stepFilters.first(where: { $0.id == id }), !row.selected else { return }
        focusFilter(row, local: scopeChoice[params.step] == true)
    }

    func addFilter(copyMasks: Bool, source: FilterLayer? = nil) {
        let current = source ?? ensureFilter()
        params.captureFilters()
        guard let index = params.filters.firstIndex(where: { $0 === current }) else { return }
        let next = current.copy(newIdentity: true)
        next.selected = false
        if copyMasks {
            next.name = String(current.name.prefix(43)) + " 副本"
        } else {
            let name = photoMode ? "通用柔焦" : ["", "分区缩星", "亮星强化", "光学柔焦"][params.step]
            var n = stepFilters.count + 1
            while stepFilters.contains(where: { $0.name == "\(name) \(n)" }) { n += 1 }
            next.name = "\(name) \(n)"
            next.masks = nil; next.on = true; next.legacy = false; next.opacity = 100
            if next.step == 3 {
                next.detail["model"] = 2
                if next.detail["softGentle"] == 1 {
                    next.detail["softFine"] = 0
                    next.detail["softCount"] = -1
                    next.detail["softRange"] = 10000
                }
                for key in ["softGentle", "softSmall", "softRest"] { next.detail[key] = 0 }
            }
            if next.step > 1 && !StarRange.active(next.detail, next.step) {
                next.detail.merge(StarRange.defaults(next.step)) { _, new in new }
            }
        }
        params.filters.insert(next, at: index + 1)
        focusFilter(next, local: false)
    }

    func addGentleFilter() {
        guard !photoMode, params.manual, params.step == 3 else { return }
        ensureFilter()
        params.captureFilters()
        guard let last = params.filters.lastIndex(where: { $0.step == 3 }) else { return }
        let row = initialFilter()
        row.id = UUID().uuidString
        row.selected = false
        row.masks = nil
        row.legacy = false
        var name = "细星轻柔", n = 2
        while stepFilters.contains(where: { $0.name == name }) { name = "细星轻柔 \(n)"; n += 1 }
        row.name = name
        for key in Array(row.detail.keys) { row.detail[key] = spec.controls[key]?[2] }
        row.detail.merge(["model": 2, "softFine": 1, "softSmall": 1, "softRange": 10000, "softRest": 2, "softFade": 0, "softGentle": 1,
                          "amount": 110, "size": 95, "swell": 72, "coreStrength": 18, "rescue": 0]) { _, new in new }
        params.filters.insert(row, at: last + 1)
        focusFilter(row, local: false)
    }

    func moveFilter(_ row: FilterLayer, by direction: Int) {
        let rows = stepFilters
        guard let idx = rows.firstIndex(where: { $0 === row }), rows.indices.contains(idx + direction),
              let a = params.filters.firstIndex(where: { $0 === row }),
              let b = params.filters.firstIndex(where: { $0 === rows[idx + direction] }) else { return }
        params.filters.swapAt(a, b)
        filterPanel.refresh()
        parametersChanged()
    }

    func deleteFilter(_ row: FilterLayer) {
        let rows = stepFilters
        guard rows.count > 1, let index = rows.firstIndex(where: { $0 === row }) else { return }
        params.captureFilters()
        params.filters.removeAll { $0 === row }
        let remaining = stepFilters
        focusFilter(params.current(params.step) ?? remaining[min(index, remaining.count - 1)], local: false)
    }
}
