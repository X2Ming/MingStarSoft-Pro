// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

// Working controls project one row of each step onto the existing slider bank.
// The canonical history keeps each mask and each custom curve exactly once.
final class FilterLayer {
    let step: Int
    var id: String
    var name: String
    var on = true
    var selected = true
    var legacy = false
    var opacity = 100
    var detail: [String: Int]
    var masks: [LocalMask]?
    var inCurve: [[Int]]?
    var outCurve: [[Int]]?

    init(step: Int, id: String, name: String, detail: [String: Int]) {
        self.step = step
        self.id = id
        self.name = name
        self.detail = detail
    }

    convenience init(dict: [String: Any]) {
        let detail = (dict["detail"] as? [String: NSNumber] ?? [:]).mapValues { $0.intValue }
        self.init(step: dict["step"] as? Int ?? 1, id: dict["id"] as? String ?? "",
                  name: dict["name"] as? String ?? "滤镜", detail: detail)
        selected = dict["selected"] as? Bool ?? false
        on = dict["on"] as? Bool ?? true
        legacy = dict["legacy"] as? Bool ?? false
        opacity = dict["opacity"] as? Int ?? 100
        inCurve = dict["inCurve"] as? [[Int]]
        outCurve = dict["outCurve"] as? [[Int]]
        masks = (dict["masks"] as? [[String: Any]])?.map { LocalMask.fromDict($0) }
    }

    func copy(newIdentity: Bool = false) -> FilterLayer {
        let layer = FilterLayer(step: step, id: newIdentity ? UUID().uuidString : id, name: name, detail: detail)
        layer.on = on; layer.selected = selected; layer.legacy = legacy; layer.opacity = opacity
        layer.inCurve = inCurve; layer.outCurve = outCurve
        layer.masks = masks?.map { m in
            let item = m.clone()
            if newIdentity { item.id = UUID().uuidString }
            return item
        }
        return layer
    }

    func workerDict() -> [String: Any] {
        var dict: [String: Any] = ["step": step, "id": id, "name": name, "on": on,
                                    "selected": selected, "opacity": opacity, "detail": detail]
        if legacy { dict["legacy"] = true }
        if step == 1 { dict["inCurve"] = inCurve; dict["outCurve"] = outCurve }
        if let masks, !masks.isEmpty {
            dict["masks"] = masks.map { item -> [String: Any] in
                if step == 1 { return item.toZoneDict() }
                if legacy { return item.toWorkerDict() }
                var d = item.toZoneDict()
                d["source"] = item.source; d["anchor"] = item.anchor
                d["include"] = item.include; d["exclude"] = item.exclude
                return d
            }
        }
        return dict
    }

    var rangeLabel: String {
        if !on { return "已关闭" }
        if legacy { return "旧版蒙版" }
        let enabled = (masks ?? []).filter { $0.on }
        let negative = enabled.filter { $0.polarity == "exclude" }.count
        let positive = enabled.count - negative
        return (positive > 0 ? "局部 ＋\(positive)" : "全图") + (negative > 0 ? " −\(negative)" : "")
    }
}

extension RenderParams {
    func current(_ step: Int) -> FilterLayer? {
        filters.first { $0.step == step && $0.selected }
    }

    func captureFilters() {
        guard let detail else { return }
        for row in filters where row.selected {
            for k in Array(row.detail.keys) {
                if let n = detail[k] { row.detail[k] = n }
            }
            switch row.step {
            case 1: row.masks = zoneMasks; row.inCurve = inCurve; row.outCurve = outCurve
            case 2: row.masks = boostMasks
            case 3: row.masks = localMasks
            default: break
            }
        }
    }

    func project(_ row: FilterLayer) {
        if detail == nil { detail = [:] }
        detail?.merge(row.detail) { _, new in new }
        switch row.step {
        case 1: zoneMasks = row.masks; inCurve = row.inCurve; outCurve = row.outCurve
        case 2: boostMasks = row.masks
        case 3: localMasks = row.masks
        default: break
        }
    }

    func focus(_ row: FilterLayer) {
        captureFilters()
        for other in filters where other.step == row.step { other.selected = other === row }
        project(row)
    }
}
