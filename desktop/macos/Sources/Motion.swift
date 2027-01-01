// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa

// One clock for the small controls currently in motion. Values are visual
// only. They never publish edits, request renders or copy the image.
@MainActor
final class MotionValue {
    private weak var view: NSView?
    private var startTime: TimeInterval = 0
    private var duration: TimeInterval = 0
    private var start: CGFloat = 0
    private var end: CGFloat = 0
    private var active = false
    private(set) var value: CGFloat = 0

    static func allowed(in view: NSView) -> Bool {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              !view.isHiddenOrHasHiddenAncestor, let window = view.window else { return false }
        return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }

    func display(_ model: CGFloat) -> CGFloat { active ? value : model }

    static func ease(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        return 1 - (1 - x) * (1 - x) * (1 - x)
    }

    func move(from: CGFloat, to: CGFloat, in view: NSView, duration: TimeInterval = 0.16) {
        guard from != to else { return }
        start = display(from)
        end = to
        self.view = view
        guard duration > 0, start != end, Self.allowed(in: view) else {
            finish()
            return
        }
        self.duration = duration
        startTime = ProcessInfo.processInfo.systemUptime
        value = start
        if !active { active = true; Clock.shared.insert(self) }
        view.needsDisplay = true
    }

    private func finish() {
        active = false
        value = end
        view?.needsDisplay = true
        view = nil
    }

    private func advance(_ now: TimeInterval, reduce: Bool) -> Bool {
        guard active, let host = view, !reduce, !host.isHiddenOrHasHiddenAncestor,
              host.window?.occlusionState.contains(.visible) == true, now < startTime + duration else {
            finish()
            return false
        }
        value = start + (end - start) * Self.ease(CGFloat((now - startTime) / duration))
        host.needsDisplay = true
        return true
    }

    @MainActor
    private final class Clock: NSObject {
        static let shared = Clock()
        private var timer: Timer?
        private var tracks: [MotionValue] = []

        func insert(_ item: MotionValue) {
            if !tracks.contains(where: { $0 === item }) { tracks.append(item) }
            guard timer == nil else { return }
            let next = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick(_:)), userInfo: nil, repeats: true)
            next.tolerance = 0.002
            timer = next
            RunLoop.main.add(next, forMode: .common)
        }

        @objc private func tick(_ sender: Timer) {
            let now = ProcessInfo.processInfo.systemUptime
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            tracks.removeAll { !$0.advance(now, reduce: reduce) }
            if tracks.isEmpty {
                sender.invalidate()
                timer = nil
            }
        }
    }

    static func reveal(_ view: NSView) {
        guard allowed(in: view) else { view.alphaValue = 1; return }
        view.alphaValue = 0.32
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.135
            view.animator().alphaValue = 1
        }
    }

    static func color(_ a: NSColor, _ b: NSColor, _ weight: CGFloat) -> NSColor {
        if weight <= 0 { return a }
        if weight >= 1 { return b }
        if a == .clear { return b.withAlphaComponent(b.alphaComponent * weight) }
        if b == .clear { return a.withAlphaComponent(a.alphaComponent * (1 - weight)) }
        return a.blended(withFraction: weight, of: b) ?? b
    }
}
