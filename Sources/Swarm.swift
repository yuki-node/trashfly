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

    static func pose(id: Int, time: TimeInterval, in p: DockPlacement, startingAtOrbit: Bool = false) -> Pose {
        let icon = p.icon
        let seed = Double(id)
        let cycle = 13.0 + 0.71 * seed
        let elapsed = time + (startingAtOrbit ? 0 : seed * 4.37)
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

// Times use the same clock as FlyPath. Keep each new fly's phase after it joins the swarm.
struct FlyInteractions {
    private struct Escape {
        let began: TimeInterval
        let origin: CGPoint
        let refuge: CGPoint
        var returning: TimeInterval?
    }

    private struct Fly {
        var arrival: TimeInterval?
        var escape: Escape?
    }

    private var flies: [Fly] = []
    private var lastPointer: (point: CGPoint, time: TimeInterval)?
    private var startled = false
    var count: Int { flies.count }

    mutating func setCount(_ count: Int, arriving: Bool, time: TimeInterval) {
        if count < flies.count { flies.removeLast(flies.count - count) }
        let existing = flies.count
        for id in existing..<count {
            let delay = 0.32 + Double(id - existing) * 0.22
            flies.append(Fly(arrival: arriving ? time + delay : nil))
        }
    }

    mutating func resetPointer() {
        lastPointer = nil
        startled = false
        for id in flies.indices { flies[id].escape = nil }
    }

    private func blend(_ from: CGPoint, _ to: CGPoint, _ fraction: Double) -> CGPoint {
        let u = min(1, max(0, fraction))
        let w = u * u * (3 - 2 * u)
        return CGPoint(x: from.x + (to.x - from.x) * w, y: from.y + (to.y - from.y) * w)
    }

    private func bounded(_ point: CGPoint, in p: DockPlacement) -> CGPoint {
        let box = p.overlayFrame.insetBy(dx: 7, dy: 6)
        return CGPoint(x: min(box.maxX, max(box.minX, point.x)), y: min(box.maxY, max(box.minY, point.y)))
    }

    func pose(id: Int, time: TimeInterval, in p: DockPlacement) -> FlyPath.Pose? {
        let fly = flies[id]
        let center = CGPoint(x: p.icon.midX, y: p.icon.midY)
        var flightTime = time
        if let arrival = fly.arrival {
            let age = time - arrival
            guard age >= 0 else { return nil }
            // Start each arrival at the beginning of its own orbit, then land on the rim.
            flightTime = age
        }
        var pose = FlyPath.pose(id: id, time: flightTime, in: p, startingAtOrbit: fly.arrival != nil)
        if let arrival = fly.arrival, time - arrival < 1.2 {
            let side: CGFloat = id.isMultiple(of: 2) ? -76 : 76
            let entry: CGPoint
            switch p.edge {
            case .bottom: entry = CGPoint(x: center.x + side, y: p.icon.maxY + 115)
            case .left: entry = CGPoint(x: p.icon.maxX + 115, y: center.y + side)
            case .right: entry = CGPoint(x: p.icon.minX - 115, y: center.y + side)
            }
            let point = blend(bounded(entry, in: p), pose.point, (time - arrival) / 1.2)
            pose = FlyPath.Pose(point: point, perched: false)
        }
        guard let escape = fly.escape, time >= escape.began else { return pose }
        // Store offsets so motion follows the bin during Dock magnification.
        let origin = CGPoint(x: center.x + escape.origin.x, y: center.y + escape.origin.y)
        let refuge = CGPoint(x: center.x + escape.refuge.x, y: center.y + escape.refuge.y)
        let age = max(0, time - escape.began)
        var point = blend(origin, refuge, age / 0.32)
        point.x += sin(age * 5) * min(4, age * 8)
        point.y += sin(age * 7) * min(3, age * 7)
        if let returning = escape.returning {
            if time >= returning + 1.15 { return pose }
            point = blend(point, pose.point, (time - returning) / 1.15)
        }
        return FlyPath.Pose(point: bounded(point, in: p), perched: false)
    }

    mutating func sample(pointer: CGPoint, fileDrag: Bool, time: TimeInterval, in p: DockPlacement) {
        let nearBin = p.icon.insetBy(dx: -55, dy: -55).contains(pointer)
        for id in flies.indices {
            guard var escape = flies[id].escape else { continue }
            if let returning = escape.returning {
                if time >= returning + 1.15 { flies[id].escape = nil }
            } else if !nearBin && time >= escape.began + 1.45 {
                escape.returning = time
                flies[id].escape = escape
            }
        }
        let previous = lastPointer
        if let previous, time - previous.time < 0.008 { return }
        lastPointer = (pointer, time)
        guard let previous, time - previous.time < 0.25 else { return }
        if startled {
            if !nearBin { startled = false }
            return
        }
        let dx = pointer.x - previous.point.x, dy = pointer.y - previous.point.y
        let distance = hypot(dx, dy)
        guard (fileDrag && nearBin) || distance / (time - previous.time) >= 520 else { return }

        // A fast sweep can cross a fly entirely between two animation frames.
        var nearby: [(id: Int, distance: CGFloat, point: CGPoint)] = []
        for id in flies.indices where flies[id].escape == nil {
            guard let point = pose(id: id, time: time, in: p)?.point else { continue }
            let dot = (point.x - previous.point.x) * dx + (point.y - previous.point.y) * dy
            let u = distance > 0 ? min(1, max(0, dot / (distance * distance))) : 1
            let closest = CGPoint(x: previous.point.x + dx * u, y: previous.point.y + dy * u)
            let gap = hypot(point.x - closest.x, point.y - closest.y)
            if gap <= (fileDrag ? 48 : 34) { nearby.append((id, gap, point)) }
        }
        for fly in nearby.sorted(by: { $0.distance < $1.distance }).prefix(2) {
            let vx = fly.point.x - pointer.x, vy = fly.point.y - pointer.y
            let length = hypot(vx, vy)
            let direction = length > 1 ? CGPoint(x: vx / length, y: vy / length) :
                CGPoint(x: distance > 0 ? dx / distance : 0, y: distance > 0 ? dy / distance : 1)
            func destination(along d: CGPoint) -> CGPoint {
                bounded(CGPoint(x: fly.point.x + d.x * 88, y: fly.point.y + d.y * 88), in: p)
            }
            var refugePoint = destination(along: direction)
            if hypot(refugePoint.x - fly.point.x, refugePoint.y - fly.point.y) < 38 {
                // At the screen edge, take the perpendicular route with more room.
                let left = destination(along: CGPoint(x: -direction.y, y: direction.x))
                let right = destination(along: CGPoint(x: direction.y, y: -direction.x))
                refugePoint = hypot(left.x - pointer.x, left.y - pointer.y) > hypot(right.x - pointer.x, right.y - pointer.y) ? left : right
            }
            let origin = CGPoint(x: fly.point.x - p.icon.midX, y: fly.point.y - p.icon.midY)
            let refuge = CGPoint(x: refugePoint.x - p.icon.midX, y: refugePoint.y - p.icon.midY)
            flies[fly.id].escape = Escape(began: time, origin: origin, refuge: refuge)
        }
        startled = !nearby.isEmpty
    }
}

final class FlyView: NSView {
    var placement: DockPlacement?
    var interactions = FlyInteractions()
    var departure: TimeInterval?
    let start = ProcessInfo.processInfo.systemUptime

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        guard let p = placement, let window, interactions.count > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let t = (departure ?? now) - start
        let scatter = departure.map { min(1, (now - $0) / Swarm.departureTime) } ?? 0
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setShouldAntialias(false)
        context.setAlpha(1 - scatter * scatter)
        for id in 0..<interactions.count {
            guard let pose = interactions.pose(id: id, time: t, in: p) else { continue }
            let last = interactions.pose(id: id, time: t - 0.06, in: p) ?? pose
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
    private let dragBoard = NSPasteboard(name: .drag)
    private var idleDragRevision: Int?
    private var fileDrag = false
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

    func setPopulation(_ count: Int, arriving: Bool = false) {
        let t = ProcessInfo.processInfo.systemUptime - view.start
        if target > 0, count == 0, panel.isVisible {
            view.departure = ProcessInfo.processInfo.systemUptime
        } else if count > 0 || view.departure == nil {
            if view.departure != nil { view.interactions.setCount(0, arriving: false, time: t) }
            view.departure = nil
            view.interactions.setCount(count, arriving: arriving, time: t)
        }
        target = count
        if !isFlying { hide() }
    }

    func place(_ p: DockPlacement?) {
        guard let p, isFlying else { hide(); return }
        if let previous = view.placement, previous.screen != p.screen || previous.edge != p.edge {
            view.interactions.resetPointer()
        }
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
        view.interactions.setCount(target, arriving: false, time: 0)
        view.interactions.resetPointer()
        idleDragRevision = nil
        fileDrag = false
    }

    private func tick() {
        if let start = view.departure, ProcessInfo.processInfo.systemUptime - start >= Self.departureTime {
            hide()
        } else {
            if let p = view.placement, view.departure == nil {
                let revision = dragBoard.changeCount
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    idleDragRevision = revision
                    fileDrag = false
                } else if idleDragRevision != revision {
                    // Inspect advertised types only, never read dragged file paths.
                    fileDrag = dragBoard.types?.contains(.fileURL) == true
                    idleDragRevision = revision
                }
                view.interactions.sample(pointer: NSEvent.mouseLocation, fileDrag: fileDrag,
                                         time: ProcessInfo.processInfo.systemUptime - view.start, in: p)
            }
            view.needsDisplay = true
        }
    }
}
