// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
import Cocoa
import SceneKit
import QuartzCore

// Native macOS SceneKit + Core Animation adaptation of the four-turn studio startup shot.
// Mirrors desktop/StartupIntro.cs math, timing, liquid morph, ink wash and smooth skip.

extension MainWindowController {
    private static func allowStartupIntro() -> Bool {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return false }
        if AppPaths.preferLowMemory { return false }
        if ProcessInfo.processInfo.environment["STARSOFT_LOW_MEMORY"] == "1" { return false }
        if ProcessInfo.processInfo.activeProcessorCount < 4 { return false }
        return true
    }

    func startIntro(fromPhotoshop: Bool = false) {
        guard let host = introHostView,
              let iconAnchor = welcomeIconView,
              let copyStack = emptyHintBox,
              Self.allowStartupIntro(),
              startupIntro == nil else { return }

        guard let brandImage = Theme.loadBrandIcon() else { return }
        let intro = StartupIntroView(
            brandImage: brandImage,
            anchorView: iconAnchor,
            welcomeStack: copyStack,
            fromPhotoshop: fromPhotoshop
        )
        intro.translatesAutoresizingMaskIntoConstraints = false
        if fromPhotoshop {
            host.addSubview(intro)
        } else {
            host.addSubview(intro, positioned: .below, relativeTo: canvasAddBar)
        }
        NSLayoutConstraint.activate([
            intro.topAnchor.constraint(equalTo: host.topAnchor),
            intro.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            intro.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            intro.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
        host.layoutSubtreeIfNeeded()

        startupIntro = intro
        loadingOverlay.alphaValue = 0

        introKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, let view = self.startupIntro else { return event }
            view.skip()
            if event.keyCode == 53 { return nil } // Consume Esc
            return event
        }
        introMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, let view = self.startupIntro else { return event }
            view.skip()
            if view.fromPhotoshop && self.viewport.window === event.window {
                let pt = self.viewport.convert(event.locationInWindow, from: nil)
                if self.viewport.bounds.contains(pt) { return nil }
            }
            return event
        }

        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.introFrame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        introTimer = timer
        intro.advance()
    }

    private func introFrame() {
        guard let intro = startupIntro else { return }
        if sheetBackdrop != nil { intro.skip() }
        if window?.isMiniaturized == true || !intro.advance() {
            stopIntro()
        } else if !loadingOverlay.isHidden {
            loadingOverlay.alphaValue = max(0, min(1, 1 - intro.alphaValue))
        }
    }

    func stopIntro() {
        introTimer?.invalidate()
        introTimer = nil
        if let m = introKeyMonitor { NSEvent.removeMonitor(m); introKeyMonitor = nil }
        if let m = introMouseMonitor { NSEvent.removeMonitor(m); introMouseMonitor = nil }
        welcomeIconView?.alphaValue = 1
        emptyHintBox?.alphaValue = 1
        loadingOverlay?.alphaValue = 1
        startupIntro?.tearDown()
        startupIntro?.removeFromSuperview()
        startupIntro = nil
    }
}

final class StartupIntroView: NSView {
    static let dockStart: Double = 3.04
    static let dockEnd: Double = 5.0
    static let inkStart: Double = 2.0
    static let inkEnd: Double = 3.22
    static let skipDuration: Double = 0.30
    static let iconSize: Double = 54.0

    let fromPhotoshop: Bool
    private weak var anchorView: NSView?
    private weak var welcomeStack: NSView?

    private let stageLayer = CALayer()
    private let bgGradient = CAGradientLayer()
    private let titleLayer = CALayer()
    private let skipHintLayer = CATextLayer()
    private let paperLayer = CAShapeLayer()
    private let paperGrad = CAGradientLayer()
    private let shadowLayer = CAGradientLayer()
    private let sparksLayer = CALayer()
    private let iconLayer = CALayer()

    private let scnView = SCNView(frame: .zero)
    private let starNode = SCNNode()
    private let bodyNode = SCNNode()
    private let faceNode = SCNNode()
    private let eyeMaterial = SCNMaterial()
    private let bodyMaterial = SCNMaterial()
    private var basePositions: [SCNVector3] = []
    private var dropletPositions: [SCNVector3] = []
    private var baseNormals: [SCNVector3] = []
    private var baseTexCoords: [CGPoint] = []
    private var starIndices: [UInt32] = []
    private var liquidActive = false
    private let inkSurface: InkSurface

    private var startTime: CFTimeInterval = 0
    private var skipStartTime: CFTimeInterval = 0
    private var isSkipping = false
    private var poseTime: Double = 0
    private var skipFrom: Double = 0
    private var skipYaw: Double = 0
    private var previousTime: Double = 0
    private var slowFrames: Int = 0
    private var paperPhase: Double = -1
    private var currentGeometryTick: Int = -1

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(brandImage: NSImage, anchorView: NSView, welcomeStack: NSView, fromPhotoshop: Bool) {
        self.anchorView = anchorView
        self.welcomeStack = welcomeStack
        self.fromPhotoshop = fromPhotoshop
        self.inkSurface = InkSurface(image: brandImage)
        super.init(frame: .zero)

        wantsLayer = true
        layer?.masksToBounds = true

        setupStage(brandImage: brandImage)
        setupSceneKit()

        anchorView.alphaValue = 0
        welcomeStack.alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupStage(brandImage: NSImage) {
        guard let root = layer else { return }

        stageLayer.masksToBounds = true
        bgGradient.type = .radial
        bgGradient.colors = [
            NSColor(srgbRed: 43/255, green: 43/255, blue: 48/255, alpha: 1).cgColor,
            NSColor(srgbRed: 9/255, green: 9/255, blue: 11/255, alpha: 1).cgColor
        ]
        bgGradient.startPoint = CGPoint(x: 0.55, y: 0.30)
        bgGradient.endPoint = CGPoint(x: 1.05, y: 0.94)
        stageLayer.addSublayer(bgGradient)

        // Top-left title: MingStarSoft [Pro]
        let titleText = CATextLayer()
        titleText.string = "MingStarSoft"
        titleText.font = NSFont.systemFont(ofSize: 31, weight: .medium)
        titleText.fontSize = 31
        titleText.foregroundColor = NSColor(srgbRed: 243/255, green: 243/255, blue: 241/255, alpha: 1).cgColor
        titleText.contentsScale = 2
        titleText.frame = CGRect(x: 0, y: 0, width: 196, height: 40)
        let proBadge = CATextLayer()
        proBadge.string = "Pro"
        proBadge.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        proBadge.fontSize = 11
        proBadge.alignmentMode = .center
        proBadge.foregroundColor = NSColor(srgbRed: 243/255, green: 243/255, blue: 241/255, alpha: 1).cgColor
        proBadge.borderColor = NSColor(srgbRed: 243/255, green: 243/255, blue: 241/255, alpha: 1).cgColor
        proBadge.borderWidth = 1
        proBadge.cornerRadius = 4
        proBadge.contentsScale = 2
        proBadge.frame = CGRect(x: 196, y: 7, width: 32, height: 18)
        titleLayer.addSublayer(titleText)
        titleLayer.addSublayer(proBadge)
        titleLayer.frame = CGRect(x: 32, y: 26, width: 240, height: 42)
        stageLayer.addSublayer(titleLayer)

        // Top-right skip hint
        skipHintLayer.string = "点击跳过   Esc"
        skipHintLayer.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        skipHintLayer.fontSize = 12
        skipHintLayer.alignmentMode = .right
        skipHintLayer.foregroundColor = NSColor(srgbRed: 243/255, green: 243/255, blue: 241/255, alpha: 0.72).cgColor
        skipHintLayer.contentsScale = 2
        stageLayer.addSublayer(skipHintLayer)

        // Floor shadow
        shadowLayer.type = .radial
        shadowLayer.colors = [
            NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.74).cgColor,
            NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0).cgColor
        ]
        shadowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        shadowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        shadowLayer.bounds = CGRect(x: 0, y: 0, width: 646, height: 73)
        stageLayer.addSublayer(shadowLayer)

        // Orbiting sparks
        sparksLayer.bounds = CGRect(x: 0, y: 0, width: 1000, height: 820)
        sparksLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        addSpark(-252, -156, size: 18, round: false)
        addSpark(207, -192, size: 28, round: false)
        addSpark(207, 217, size: 23, round: false)
        addSpark(-250, 223, size: 12, round: false)
        addSpark(-167, -224, size: 8, round: true)
        addSpark(310, -14, size: 6, round: true)
        addSpark(132, 284, size: 9, round: true)
        stageLayer.addSublayer(sparksLayer)

        // Liquid porcelain tile growing behind the star
        let tileSide = CGFloat(1.5 * Self.iconSize)
        paperGrad.type = .radial
        paperGrad.colors = [
            NSColor(srgbRed: 254/255, green: 254/255, blue: 253/255, alpha: 1).cgColor,
            NSColor(srgbRed: 243/255, green: 242/255, blue: 240/255, alpha: 1).cgColor
        ]
        paperGrad.startPoint = CGPoint(x: 0.5, y: 0.5)
        paperGrad.endPoint = CGPoint(x: 1.0, y: 1.0)
        paperGrad.bounds = CGRect(x: 0, y: 0, width: tileSide, height: tileSide)
        paperGrad.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        paperLayer.frame = paperGrad.bounds
        paperGrad.mask = paperLayer
        paperGrad.opacity = 0
        stageLayer.addSublayer(paperGrad)

        root.addSublayer(stageLayer)

        // SceneKit 3D layer mounted on top of stage backdrop/tile
        scnView.translatesAutoresizingMaskIntoConstraints = false
        scnView.backgroundColor = .clear
        scnView.antialiasingMode = .multisampling4X
        scnView.isPlaying = false
        scnView.rendersContinuously = false
        addSubview(scnView)
        NSLayoutConstraint.activate([
            scnView.topAnchor.constraint(equalTo: topAnchor),
            scnView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scnView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scnView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        // Foreground real brand icon settling onto the anchor
        iconLayer.contents = brandImage
        iconLayer.contentsGravity = .resizeAspect
        iconLayer.bounds = CGRect(x: 0, y: 0, width: Self.iconSize, height: Self.iconSize)
        iconLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        iconLayer.opacity = 0
        iconLayer.zPosition = 10
        root.addSublayer(iconLayer)
    }

    private func addSpark(_ x: Double, _ y: Double, size: Double, round: Bool) {
        let box = CGRect(x: 0, y: 0, width: 2 * size, height: 2 * size)
        let grad = CAGradientLayer()
        grad.type = .radial
        grad.colors = [
            NSColor(srgbRed: 1, green: 1, blue: 252/255, alpha: 1).cgColor,
            NSColor(srgbRed: 136/255, green: 136/255, blue: 142/255, alpha: 0.85).cgColor
        ]
        grad.startPoint = CGPoint(x: 0.72, y: 0.29)
        grad.endPoint = CGPoint(x: 0.1, y: 1.0)
        grad.bounds = box
        grad.position = CGPoint(x: 500 + x, y: 410 + y)

        let mask = CAShapeLayer()
        mask.frame = box
        if round {
            mask.path = CGPath(ellipseIn: box, transform: nil)
        } else {
            let p = CGMutablePath()
            func pt(_ px: Double, _ py: Double) -> CGPoint { CGPoint(x: (px + 1) * size, y: (py + 1) * size) }
            p.move(to: pt(0, -1))
            p.addCurve(to: pt(0.44, -0.28), control1: pt(0.22, -1), control2: pt(0.13, -0.44))
            p.addCurve(to: pt(1, 0), control1: pt(0.65, -0.16), control2: pt(1, -0.16))
            p.addCurve(to: pt(0.28, 0.44), control1: pt(1, 0.22), control2: pt(0.44, 0.13))
            p.addCurve(to: pt(0, 1), control1: pt(0.16, 0.65), control2: pt(0.16, 1))
            p.addCurve(to: pt(-0.44, 0.28), control1: pt(-0.22, 1), control2: pt(-0.13, 0.44))
            p.addCurve(to: pt(-1, 0), control1: pt(-0.65, 0.16), control2: pt(-1, 0.16))
            p.addCurve(to: pt(-0.28, -0.44), control1: pt(-1, -0.22), control2: pt(-0.44, -0.13))
            p.addCurve(to: pt(0, -1), control1: pt(-0.16, -0.65), control2: pt(-0.16, -1))
            p.closeSubpath()
            mask.path = p
        }
        grad.mask = mask
        sparksLayer.addSublayer(grad)
    }

    private func setupSceneKit() {
        let scene = SCNScene()
        scnView.scene = scene

        // Orthographic camera matching WPF camera
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        cam.orthographicScale = 500
        cam.zNear = 1
        cam.zFar = 3000
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.position = SCNVector3(0, 0, 1000)
        scene.rootNode.addChildNode(camNode)

        // Studio lighting matching StartupIntro.cs
        let amb = SCNLight()
        amb.type = .ambient
        amb.color = NSColor(srgbRed: 96/255, green: 96/255, blue: 101/255, alpha: 1)
        let ambNode = SCNNode()
        ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)

        let key = SCNLight()
        key.type = .directional
        key.color = NSColor(srgbRed: 195/255, green: 195/255, blue: 192/255, alpha: 1)
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.eulerAngles = SCNVector3(-0.78, -0.72, 0)
        scene.rootNode.addChildNode(keyNode)

        let rim = SCNLight()
        rim.type = .directional
        rim.color = NSColor(srgbRed: 95/255, green: 95/255, blue: 101/255, alpha: 1)
        let rimNode = SCNNode()
        rimNode.light = rim
        rimNode.eulerAngles = SCNVector3(0.45, 1.35, 0)
        scene.rootNode.addChildNode(rimNode)

        buildStarGeometry()

        bodyMaterial.diffuse.contents = inkSurface.cgImage
        bodyMaterial.specular.contents = NSColor(srgbRed: 74/255, green: 74/255, blue: 72/255, alpha: 1)
        bodyMaterial.shininess = 0.25
        bodyMaterial.lightingModel = .blinn
        bodyMaterial.isDoubleSided = true
        bodyMaterial.transparencyMode = .aOne

        let geo = makeStarSCNGeometry(positions: basePositions)
        geo.materials = [bodyMaterial]
        bodyNode.geometry = geo
        starNode.addChildNode(bodyNode)

        // Eyes
        eyeMaterial.diffuse.contents = NSColor(srgbRed: 27/255, green: 27/255, blue: 29/255, alpha: 1)
        eyeMaterial.specular.contents = NSColor(srgbRed: 84/255, green: 84/255, blue: 87/255, alpha: 1)
        eyeMaterial.shininess = 0.4
        eyeMaterial.lightingModel = .blinn
        let eyeGeo = SCNSphere(radius: 1.0)
        eyeGeo.segmentCount = 24
        eyeGeo.materials = [eyeMaterial]
        for sign in [-1.0, 1.0] {
            let eye = SCNNode(geometry: eyeGeo)
            eye.scale = SCNVector3(18, 27, 11)
            eye.position = SCNVector3(sign * 39, 25, 111)
            faceNode.addChildNode(eye)
        }
        starNode.addChildNode(faceNode)
        scene.rootNode.addChildNode(starNode)
    }

    private func buildStarGeometry() {
        let n = 96, m = 36
        basePositions.removeAll(); basePositions.reserveCapacity(n * (m + 1))
        dropletPositions.removeAll(); dropletPositions.reserveCapacity(n * (m + 1))
        baseTexCoords.removeAll(); baseTexCoords.reserveCapacity(n * (m + 1))
        starIndices.removeAll(); starIndices.reserveCapacity(n * m * 6)

        for i in 0..<n {
            let oct = i * 8 / n
            var k = Double(i) * 8.0 / Double(n) - Double(oct)
            if oct % 2 != 0 { k = 1 - k }
            let j = 1 - k
            var x = 162 * j * j * k + 135 * j * k * k + 99 * k * k * k
            var y = 252 * j * j * j + 756 * j * j * k + 459 * j * k * k + 99 * k * k * k
            if oct % 4 == 1 || oct % 4 == 2 { swap(&x, &y) }
            if oct >= 4 { x = -x }
            if oct >= 2 && oct < 6 { y = -y }
            let angle = 2 * Double.pi * Double(i) / Double(n)
            let r = 133.0
            for h in 0...m {
                let phi = Double.pi * (Double(h) / Double(m) - 0.5)
                let z = sin(phi), c = cos(phi)
                let f = z * z * (1.65 - 0.65 * z * z)
                let px = c * (x * (1 - f) + r * sin(angle) * f)
                let py = c * (y * (1 - f) + r * cos(angle) * f)
                let pz = z * 118.0
                basePositions.append(SCNVector3(px, py, pz))
                let dist = max(1e-6, sqrt(px * px + py * py + pz * pz))
                let ny = py / dist
                let dx = 149 * (px / dist) * (1 - 0.14 * ny) + 14 * ny * ny * ny
                let dy = 156 * ny + 37 * pow(max(0, ny), 5)
                let dz = 140 * (pz / dist)
                dropletPositions.append(SCNVector3(dx, dy, dz))
                baseTexCoords.append(CGPoint(x: 0.5 + px / 504.0, y: 0.5 - py / 504.0))
                if h == m { continue }
                let a = UInt32(i * (m + 1) + h)
                let b = UInt32(((i + 1) % n) * (m + 1) + h)
                starIndices.append(a); starIndices.append(a + 1); starIndices.append(b)
                starIndices.append(a + 1); starIndices.append(b + 1); starIndices.append(b)
            }
        }
        baseNormals = computeNormals(positions: basePositions, indices: starIndices)
    }

    private func computeNormals(positions: [SCNVector3], indices: [UInt32]) -> [SCNVector3] {
        var nx = [Double](repeating: 0, count: positions.count)
        var ny = [Double](repeating: 0, count: positions.count)
        var nz = [Double](repeating: 0, count: positions.count)
        for i in stride(from: 0, to: indices.count, by: 3) {
            let ia = Int(indices[i]), ib = Int(indices[i + 1]), ic = Int(indices[i + 2])
            let a = positions[ia], b = positions[ib], c = positions[ic]
            let ux = Double(b.x - a.x), uy = Double(b.y - a.y), uz = Double(b.z - a.z)
            let vx = Double(c.x - a.x), vy = Double(c.y - a.y), vz = Double(c.z - a.z)
            let cx = uy * vz - uz * vy, cy = uz * vx - ux * vz, cz = ux * vy - uy * vx
            nx[ia] += cx; ny[ia] += cy; nz[ia] += cz
            nx[ib] += cx; ny[ib] += cy; nz[ib] += cz
            nx[ic] += cx; ny[ic] += cy; nz[ic] += cz
        }
        var out = [SCNVector3]()
        out.reserveCapacity(positions.count)
        for i in 0..<positions.count {
            let len = max(1e-6, sqrt(nx[i] * nx[i] + ny[i] * ny[i] + nz[i] * nz[i]))
            out.append(SCNVector3(nx[i] / len, ny[i] / len, nz[i] / len))
        }
        return out
    }

    private func makeStarSCNGeometry(positions: [SCNVector3], normals: [SCNVector3]? = nil) -> SCNGeometry {
        let vSrc = SCNGeometrySource(vertices: positions)
        let nSrc = SCNGeometrySource(normals: normals ?? baseNormals)
        let tSrc = SCNGeometrySource(textureCoordinates: baseTexCoords)
        let elem = SCNGeometryElement(indices: starIndices, primitiveType: .triangles)
        return SCNGeometry(sources: [vSrc, nSrc, tSrc], elements: [elem])
    }

    private func updateLiquidShape(_ amount: Double) {
        if amount <= 0.001 {
            if liquidActive {
                let geo = makeStarSCNGeometry(positions: basePositions, normals: baseNormals)
                geo.materials = [bodyMaterial]
                bodyNode.geometry = geo
                liquidActive = false
            }
            return
        }
        let tick = Int((amount * 120).rounded())
        if liquidActive && tick == currentGeometryTick { return }
        currentGeometryTick = tick
        liquidActive = true
        var pts = [SCNVector3]()
        pts.reserveCapacity(basePositions.count)
        let a = CGFloat(amount)
        for i in 0..<basePositions.count {
            let s = basePositions[i], d = dropletPositions[i]
            pts.append(SCNVector3(s.x + a * (d.x - s.x), s.y + a * (d.y - s.y), s.z + a * (d.z - s.z)))
        }
        let geo = makeStarSCNGeometry(positions: pts, normals: computeNormals(positions: pts, indices: starIndices))
        geo.materials = [bodyMaterial]
        bodyNode.geometry = geo
    }

    static func ease(_ t: Double, _ start: Double, _ end: Double) -> Double {
        let u = min(1, max(0, (t - start) / (end - start)))
        return u * u * (3 - 2 * u)
    }

    private static func dockRemaining(_ t: Double) -> Double {
        let u = min(1, max(0, (dockEnd - t) / (dockEnd - dockStart)))
        return u * u * u * (4 - 3 * u)
    }

    private static func rampDistance(_ elapsed: Double, _ duration: Double) -> Double {
        0.5 * (elapsed - duration / Double.pi * sin(Double.pi * elapsed / duration))
    }

    static func turns(_ t: Double) -> Double {
        let start = 0.07, cruise = 0.27, brake = 0.47, stop = inkStart
        let speed = 4.0 / ((cruise - start) * 0.5 + (brake - cruise) + (stop - brake) * 0.5)
        if t <= start { return 0 }
        if t >= stop { return 4 }
        if t < cruise { return speed * rampDistance(t - start, cruise - start) }
        if t < brake { return speed * (t - (start + cruise) * 0.5) }
        return 4.0 - speed * rampDistance(stop - t, stop - brake)
    }

    private func updateLiquidTile(_ u: Double) {
        if abs(u - paperPhase) < 0.0005 { return }
        paperPhase = u
        let half = Self.iconSize * 0.5
        let spread = Self.ease(u, 0, 0.60)
        let wave = 4 * u * (1 - u)
        let path = CGMutablePath()
        for i in 0..<128 {
            let a = Double(i) * Double.pi / 64.0
            let x = cos(a), y = sin(a)
            let hi = max(abs(x), abs(y)), sum = abs(x) + abs(y)
            let corner = 0.5
            let square = sum <= 1.5 * hi ? 1.0 / hi : corner * sum + sqrt(corner * corner * (sum * sum - 2) + 0.25)
            let flow = 0.14 * y + 0.12 * sin(3 * a - 4 * u) + 0.05 * sin(5 * a + 2 * u)
            var radius = (0.14 + 0.80 * spread) * (1 + wave * flow)
            let settle = Self.ease(u + 0.07 * wave * (x - y), 0.32, 0.95)
            radius += (square - radius) * settle + 0.034 * sin(Double.pi * settle)
            let pt = CGPoint(x: half * (1.5 + x * radius + 0.05 * wave), y: half * (1.5 + y * radius - 0.09 * wave))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        paperLayer.path = path
    }

    func tearDown() {
        scnView.isPlaying = false
        scnView.scene = nil
    }

    func skip() {
        if isSkipping { return }
        isSkipping = true
        skipStartTime = CACurrentMediaTime()
        skipFrom = poseTime
        skipYaw = remainder(Double(starNode.eulerAngles.y) * 180.0 / Double.pi, 360.0)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stageLayer.frame = bounds
        bgGradient.frame = bounds
        skipHintLayer.frame = CGRect(x: max(0, bounds.width - 180), y: 36, width: 148, height: 22)
        CATransaction.commit()
    }

    @discardableResult
    func advance() -> Bool {
        let now = CACurrentMediaTime()
        if isSkipping {
            let elapsed = now - skipStartTime
            let start = max(Self.inkStart, skipFrom)
            let duration = min(Self.skipDuration, Self.dockEnd - start)
            if duration <= 0 { return false }
            let p = min(1, max(0, elapsed / duration))
            let t = start + (Self.dockEnd - start) * p
            let align = Self.ease(p, 0.04, 0.40)
            poseAt(t: t, spinTime: skipFrom + (Self.inkStart - skipFrom) * align, angleDeg: skipYaw * (1 - align))
            return elapsed < duration
        }
        if startTime == 0 { startTime = now; previousTime = 0 }
        let t = now - startTime
        slowFrames = (t - previousTime > 0.085) ? slowFrames + 1 : 0
        previousTime = t
        if t >= Self.dockEnd || slowFrames >= 5 || bounds.height < 360 || bounds.width < 460 {
            return false
        }
        poseTime = t
        poseAt(t: t, spinTime: t, angleDeg: 360.0 * Self.turns(t))
        return true
    }

    private func poseAt(t: Double, spinTime: Double, angleDeg: Double) {
        let fluid = Self.ease(t, 2.25, 2.77) - Self.ease(t, 2.77, 3.42)
        updateLiquidShape(fluid)

        let lift = Self.ease(spinTime, 0.07, 0.70) - Self.ease(spinTime, 0.70, Self.inkStart)
        let match = Self.ease(t, 2.10, 3.36)
        let fold = Self.ease(t, 3.39, 3.78)
        let w = Double(bounds.width), h = Double(bounds.height)
        let scale = min(0.54, min(h / 1450.0, w / 1360.0))
        let edge = Self.iconSize + (scale * 550.0 - Self.iconSize) * Self.dockRemaining(t)

        // Anchor center in flipped coordinates
        let center: CGPoint
        if fromPhotoshop {
            center = CGPoint(x: w * 0.5, y: h * 0.5 - 60)
        } else if let anchor = anchorView {
            let localCenter = CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY)
            center = anchor.convert(localCenter, to: self)
        } else {
            center = CGPoint(x: w * 0.5, y: h * 0.5 - 40)
        }
        let y = Double(center.y) - 0.27 * (edge - Self.iconSize)
        let size = scale * (1 - match) + edge * (60.0 / 128.0 / 504.0) * match

        let decor = isSkipping ? t + min(0, skipFrom - Self.inkStart) * (1 - Self.ease(t, Self.inkStart, 2.47)) : t
        let inkAlpha = Float(1 - Self.ease(decor, 1.90, 2.83))
        let titleAlpha = Float(1 - Self.ease(decor, 1.88, 2.66))
        let shadowAlpha = Float(1 - Self.ease(t, 2.06, 2.94))

        if let updated = inkSurface.paint(phase: (t - Self.inkStart) / (Self.inkEnd - Self.inkStart), flat: Self.ease(t, 2.94, 3.51)) {
            bodyMaterial.diffuse.contents = updated
        }
        let specGray = CGFloat(74.0 / 255.0 * (1 - Self.ease(t, 2.25, 3.16)))
        bodyMaterial.specular.contents = NSColor(srgbRed: specGray, green: specGray, blue: specGray * 0.97, alpha: 1)

        let eyeVal = CGFloat((27 + 228 * Self.ease(t, 2.41, 2.65)) / 255.0)
        eyeMaterial.diffuse.contents = NSColor(srgbRed: eyeVal, green: eyeVal, blue: min(1, eyeVal + 2 / 255.0), alpha: 1)

        faceNode.position = SCNVector3(30 * match, -14 * match, 20 * fluid)
        let depthScale = 1 - 0.94 * Self.ease(t, 2.87, 3.55)

        // Position 3D star inside orthographic SceneKit view (y-up centered at bounds midpoint)
        if let camNode = scnView.scene?.rootNode.childNodes.first(where: { $0.camera != nil }),
           let cam = camNode.camera {
            cam.orthographicScale = h * 0.5
        }
        let cx = Double(center.x) + edge * (5.0 / 128.0) * match
        let cy = y - edge * (6.5 / 128.0) * match - 50 * scale * (1 - match) - 12 * lift
        starNode.position = SCNVector3(cx - w * 0.5, h * 0.5 - cy, 0)
        starNode.scale = SCNVector3(size, size, size * depthScale)
        let rollDeg = -7.0 + lift * 13.0
        starNode.eulerAngles = SCNVector3(0, angleDeg * Double.pi / 180.0, rollDeg * Double.pi / 180.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        sparksLayer.opacity = inkAlpha
        sparksLayer.position = CGPoint(x: w * 0.5, y: h * 0.5 - 50 * scale * (1 - match))
        var sparkT = CATransform3DMakeScale(CGFloat(scale), CGFloat(scale), 1)
        sparkT = CATransform3DRotate(sparkT, CGFloat(lift * 16.0 * sin(spinTime * 4.27) * Double.pi / 180.0), 0, 0, 1)
        sparksLayer.transform = sparkT

        titleLayer.opacity = titleAlpha
        skipHintLayer.opacity = titleAlpha
        shadowLayer.opacity = shadowAlpha
        shadowLayer.position = CGPoint(x: w * 0.5 - 118 * scale, y: h * 0.5 + 311 * scale - 50 * scale * (1 - match))
        shadowLayer.transform = CATransform3DMakeScale(CGFloat(scale), CGFloat(scale), 1)

        updateLiquidTile(max(0, min(1, (t - 2.56) / 1.04)))
        paperGrad.opacity = Float(Self.ease(t, 2.56, 2.80))
        paperGrad.position = CGPoint(x: center.x, y: y)
        paperGrad.transform = CATransform3DMakeScale(CGFloat(edge / Self.iconSize), CGFloat(edge / Self.iconSize), 1)

        iconLayer.opacity = Float(fold)
        iconLayer.position = CGPoint(x: center.x, y: y)
        iconLayer.transform = CATransform3DMakeScale(CGFloat(edge / Self.iconSize), CGFloat(edge / Self.iconSize), 1)
        scnView.alphaValue = CGFloat(1 - fold)

        stageLayer.opacity = fromPhotoshop ? 1 : Float(1 - Self.ease(t, 3.78, 4.40))
        alphaValue = fromPhotoshop ? CGFloat(1 - Self.ease(t, 4.55, Self.dockEnd)) : 1
        if !fromPhotoshop {
            welcomeStack?.alphaValue = CGFloat(Self.ease(t, 4.31, Self.dockEnd))
        }
        CATransaction.commit()
        scnView.needsDisplay = true
    }

    // 192x192 animated ink-wash arrival map (mirrors StartupIntro.cs InkSurface)
    private final class InkSurface {
        private static let N = 192
        private var arrival = [Float](repeating: 0, count: N * N)
        private var contour = [UInt8](repeating: 0, count: N * N)
        private var pixels = [UInt8](repeating: 255, count: N * N * 4)
        private var previousPhase: Double = -1
        private var previousFlat: Double = -1
        private let colorSpace = CGColorSpaceCreateDeviceRGB()
        private(set) var cgImage: CGImage

        init(image: NSImage) {
            let N = Self.N
            // Extract grayscale artwork to match the final brand silhouette
            var gray = [UInt8](repeating: 0, count: 128 * 128)
            if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let ctx = CGContext(data: &gray, width: 128, height: 128, bitsPerComponent: 8,
                                    bytesPerRow: 128, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
                ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: 128, height: 128))
            }
            let a = 7.0 * Double.pi / 180.0, cosA = cos(a), sinA = sin(a)
            for i in 0..<(N * N) {
                let x = (Double(i % N) + 0.5) * 2.0 / Double(N) - 1.0
                let y = (Double(i / N) + 0.5) * 2.0 / Double(N) - 1.0
                let u = x + 0.029 * sin(8 * y + 2 * x) + 0.012 * sin(14 * y - 7 * x)
                let v = y + 0.023 * sin(8 * x - 3 * y) + 0.010 * cos(18 * x + 7 * y)
                var d = Self.front(u + 0.24, v - 0.25, 0.03)
                d = Self.merge(d, Self.front(u - 0.035, v + 0.58, 0.12))
                d = Self.merge(d, Self.front(u - 0.52, v - 0.025, 0.18))
                d = Self.merge(d, Self.front((u - 0.035) * 0.67, v + 0.105, 0.205))
                d = Self.merge(d, Self.front(u + 0.015, v - 0.64, 0.32))
                d = Self.merge(d, Self.front(u + 0.71, v + 0.01, 0.37))
                arrival[i] = Float(min(0.90, d))
                if x * x + y * y < 0.14 { continue }
                let px = max(0, min(126.999, 69 + 30 * (cosA * x - sinA * y) - 0.5))
                let py = max(0, min(126.999, 57.5 + 30 * (sinA * x + cosA * y) - 0.5))
                let ix = Int(px), iy = Int(py)
                let j = iy * 128 + ix
                let fx = px - Double(ix), fy = py - Double(iy)
                let light = (Double(gray[j]) * (1 - fx) + Double(gray[j + 1]) * fx) * (1 - fy)
                    + (Double(gray[j + 128]) * (1 - fx) + Double(gray[j + 129]) * fx) * fy
                contour[i] = UInt8(255 * StartupIntroView.ease(light, 20, 241))
            }
            self.cgImage = Self.makeImage(pixels: &pixels, size: N, colorSpace: colorSpace)!
            _ = paint(phase: 0, flat: 0)
        }

        private static func front(_ dx: Double, _ dy: Double, _ delay: Double) -> Double {
            delay + 1.32 * sqrt(dx * dx + dy * dy)
        }

        private static func merge(_ a: Double, _ b: Double) -> Double {
            let h = max(0.12 - abs(a - b), 0)
            return min(a, b) - h * h / 0.48
        }

        private static func makeImage(pixels: inout [UInt8], size: Int, colorSpace: CGColorSpace) -> CGImage? {
            let data = Data(pixels)
            guard let provider = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(
                width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: size * 4, space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
            )
        }

        func paint(phase: Double, flat: Double) -> CGImage? {
            let p = min(1, max(0, phase))
            if abs(p - previousPhase) < 0.002 && abs(flat - previousFlat) < 0.002 { return nil }
            previousPhase = p
            previousFlat = flat
            let N = Self.N
            for i in 0..<(N * N) {
                let k = StartupIntroView.ease(p, Double(arrival[i]), Double(arrival[i]) + 0.09)
                let alpha = max(0, min(255, 255 - Int(flat * Double(contour[i]))))
                let gray = max(0, min(255, Int(221 - 204 * k) * alpha / 255))
                let blue = max(0, min(255, Int(218 - 198 * k) * alpha / 255))
                let o = i * 4
                pixels[o] = UInt8(gray)
                pixels[o + 1] = UInt8(gray)
                pixels[o + 2] = UInt8(blue)
                pixels[o + 3] = UInt8(alpha)
            }
            if let img = Self.makeImage(pixels: &pixels, size: N, colorSpace: colorSpace) {
                cgImage = img
                return img
            }
            return nil
        }
    }
}
