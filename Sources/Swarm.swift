import AppKit

enum FlyArt {
    // Each cell is one pixel of the sprite. Wings have two animation frames.
    static let open = [
        "..ww.....ww..", ".wWWw...wWWw.", ".wWWww.wwWWw.", "..wwwbbbwww..",
        "....bBBHb....", "...bBBBBbee..", "..bBBBBbeeE..", "...bBBbbee...",
        "....bb..b.b..", "...b.b......."
    ]
    static let shut = [
        ".............", "....ww.ww....", "...wWWwWWw...", "....wwbww....",
        "....bBBHb....", "...bBBBBbee..", "..bBBBBbeeE..", "...bBBbbee...",
        "....bb..b.b..", "...b.b......."
    ]
    private static let palette: [Character: NSColor] = [
        "w": NSColor(srgbRed: 0.56, green: 0.62, blue: 0.63, alpha: 0.92),
        "W": NSColor(srgbRed: 0.88, green: 0.92, blue: 0.91, alpha: 0.96),
        "b": NSColor(white: 0.10, alpha: 1), "B": NSColor(white: 0.24, alpha: 1),
        "H": NSColor(srgbRed: 0.38, green: 0.46, blue: 0.39, alpha: 1),
        "e": NSColor(srgbRed: 0.43, green: 0.21, blue: 0.18, alpha: 1),
        "E": NSColor(srgbRed: 0.72, green: 0.37, blue: 0.29, alpha: 1)
    ]
    static func draw(at center: CGPoint, pixel: CGFloat, wings: Bool, facingRight: Bool, template: Bool = false) {
        for (row, line) in (wings ? open : shut).enumerated() {
            for (col, mark) in line.enumerated() {
                guard let color = palette[mark] else { continue }
                (template ? NSColor.black : color).setFill()
                let x = facingRight ? col : line.count - 1 - col
                NSBezierPath(rect: CGRect(x: round(center.x) + CGFloat(x - 6) * pixel,
                                          y: round(center.y) + CGFloat(4 - row) * pixel,
                                          width: pixel, height: pixel)).fill()
            }
        }
    }
}

struct FlyPath {
    // Coordinates are tangential to the rim and away from the edge of the screen.
    private static func roamingOffset(id: Int, time: TimeInterval) -> CGPoint {
        let seed = Double(id + 1)
        let t = time * (1.30 + seed * 0.043) + seed * 1.731
        let step = floor(t)
        let phase = t - step
        func waypoint(_ n: Double) -> CGPoint {
            let reach = cos(n * 2.37 + seed) > 0.84 ? 1.65 : 1.0
            return CGPoint(x: sin(n * 2.09 + seed * 4.4) * 31 * reach,
                           y: (0.5 + 0.5 * cos(n * 1.67 + seed * 2.8)) * 24 * reach - 6)
        }
        let from = waypoint(step), to = waypoint(step + 1)
        let u = min(1, phase / 0.72)
        let mix = u * u * (3 - 2 * u)
        return CGPoint(x: from.x + (to.x - from.x) * mix + 2.2 * sin(t * 11 + seed),
                       y: from.y + (to.y - from.y) * mix + 1.8 * cos(t * 13 + seed))
    }

    private static func roamingPoint(offset: CGPoint, in p: DockPlacement) -> CGPoint {
        let center: CGPoint
        switch p.edge {
        case .bottom: center = CGPoint(x: p.icon.midX + offset.x, y: p.icon.maxY - p.icon.height * 0.2 + offset.y)
        case .left: center = CGPoint(x: p.icon.maxX - p.icon.width * 0.2 + offset.y, y: p.icon.midY + offset.x)
        case .right: center = CGPoint(x: p.icon.minX + p.icon.width * 0.2 - offset.y, y: p.icon.midY + offset.x)
        }
        return center
    }

    struct Pose {
        let point: CGPoint
        let perched: Bool
    }

    static func pose(id: Int, time: TimeInterval, in p: DockPlacement) -> Pose {
        let icon = p.icon
        let seed = Double(id)
        let cycle = 13.0 + 0.71 * seed
        let elapsed = time + seed * 4.37
        let lap = floor(elapsed / cycle)
        let phase = elapsed - lap * cycle
        let roam = roamingPoint(offset: roamingOffset(id: id, time: time), in: p)

        // The bin stays upright on side Docks too. Land with the feet on its top rim.
        let rim = CGPoint(x: icon.midX + icon.width * 0.19 * sin(lap * 2.4 + seed),
                          y: icon.maxY - icon.height * 0.22 + 4)
        let angle = phase * (2.7 + 0.07 * seed) + seed
        let orbit = CGPoint(x: icon.midX + icon.width * 0.23 * cos(angle),
                            y: icon.midY + icon.height * 0.17 * sin(angle))
        func glide(from: CGPoint, to: CGPoint, fraction: Double) -> CGPoint {
            let weight = fraction * fraction * (3 - 2 * fraction)
            return CGPoint(x: from.x + (to.x - from.x) * weight,
                           y: from.y + (to.y - from.y) * weight)
        }

        let takeoff = 5.5 + 0.5 * sin(seed + lap)
        let point: CGPoint
        switch phase {
        case ..<0.8: point = glide(from: roam, to: orbit, fraction: phase / 0.8)
        case ..<3.2: point = orbit
        case ..<4.0: point = glide(from: orbit, to: rim, fraction: (phase - 3.2) / 0.8)
        case ..<takeoff: point = rim
        case ..<(takeoff + 0.8): point = glide(from: rim, to: roam, fraction: (phase - takeoff) / 0.8)
        default: point = roam
        }
        let bounds = p.overlayFrame.insetBy(dx: 7, dy: 6)
        let visible = CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX),
                              y: min(max(point.y, bounds.minY), bounds.maxY))
        return Pose(point: visible, perched: phase >= 4 && phase < takeoff)
    }
}

final class FlyView: NSView {
    var placement: DockPlacement?
    var number = 0
    var departure: TimeInterval?
    let start = ProcessInfo.processInfo.systemUptime

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        guard let p = placement, let window, number > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let t = (departure ?? now) - start
        let scatter = departure.map { min(1, (now - $0) / Swarm.departureTime) } ?? 0
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(false)
        context.setAlpha(1 - scatter * scatter)
        for id in 0..<number {
            let pose = FlyPath.pose(id: id, time: t, in: p)
            let last = FlyPath.pose(id: id, time: t - 0.06, in: p)
            var point = pose.point
            let facingRight = pose.perched ? id.isMultiple(of: 2) : point.x >= last.point.x
            let angle = (Double(id) * 2.4 + 0.9)
            let tangent = cos(angle) * 95 * scatter
            let away = (46 + 45 * abs(sin(angle))) * scatter
            switch p.edge {
            case .bottom: point.x += tangent; point.y += away
            case .left: point.x += away; point.y += tangent
            case .right: point.x -= away; point.y += tangent
            }
            point.x -= window.frame.minX
            point.y -= window.frame.minY
            let flying = !pose.perched || departure != nil
            let wings = flying && Int((now - start) * 16 + Double(id)).isMultiple(of: 2)
            FlyArt.draw(at: point, pixel: 1, wings: wings, facingRight: facingRight)
        }
    }
}

final class FlyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class Swarm {
    static let departureTime = 0.85
    let view = FlyView()
    private let panel: FlyPanel
    private var timer: Timer?
    private var target = 0
    var isFlying: Bool { target > 0 || view.departure != nil }

    init() {
        panel = FlyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: true)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        view.setAccessibilityElement(false)
    }

    func setPopulation(_ count: Int) {
        if target > 0, count == 0, panel.isVisible {
            view.departure = ProcessInfo.processInfo.systemUptime
        } else if count > 0 || view.departure == nil {
            view.departure = nil
            view.number = count
        }
        target = count
        if !isFlying { hide() }
    }

    func place(_ p: DockPlacement?) {
        guard let p, isFlying else { hide(); return }
        view.placement = p
        let frame = p.overlayFrame
        if frame != panel.frame { panel.setFrame(frame, display: false) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if timer == nil {
            let animation = Timer(timeInterval: 1 / 24, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(animation, forMode: .common)
            timer = animation
        }
        tick()
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        if panel.isVisible { panel.orderOut(nil) }
        view.placement = nil
        view.departure = nil
        view.number = target
    }

    private func tick() {
        if let start = view.departure, ProcessInfo.processInfo.systemUptime - start >= Self.departureTime {
            hide()
        } else {
            view.needsDisplay = true
        }
    }
}
