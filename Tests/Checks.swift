import AppKit
import Carbon

@main
enum Checks {
    static func checkInteractions(in p: DockPlacement) {
        let center = CGPoint(x: p.icon.midX, y: p.icon.midY)
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        var arrivals = FlyInteractions()
        arrivals.setCount(0, arriving: false, time: 4)
        arrivals.setCount(3, arriving: true, time: 10)
        assert(arrivals.pose(id: 0, time: 10.2, in: p) == nil)
        let entering = arrivals.pose(id: 0, time: 10.33, in: p)!
        assert(distance(entering.point, center) > 85)
        assert(arrivals.pose(id: 1, time: 10.33, in: p) == nil)
        for id in 0..<3 {
            assert(p.icon.contains(arrivals.pose(id: id, time: 12.7, in: p)!.point))
            assert(arrivals.pose(id: id, time: 15, in: p)!.perched)
        }
        let resident = arrivals.pose(id: 0, time: 17, in: p)!.point
        arrivals.setCount(4, arriving: true, time: 17)
        assert(arrivals.pose(id: 0, time: 17, in: p)!.point == resident)
        assert(arrivals.pose(id: 3, time: 17, in: p) == nil)
        arrivals.setCount(1, arriving: true, time: 17.1)
        assert(arrivals.count == 1)

        var ordinary = FlyInteractions()
        ordinary.setCount(8, arriving: false, time: 4)
        let still = ordinary.pose(id: 0, time: 4.4, in: p)!
        assert(still.perched)
        let start = CGPoint(x: still.point.x - 3, y: still.point.y)
        var slow = ordinary
        slow.sample(pointer: start, fileDrag: false, time: 4.36, in: p)
        slow.sample(pointer: still.point, fileDrag: false, time: 4.4, in: p)
        assert(slow.pose(id: 0, time: 4.8, in: p)!.perched)

        for dragging in [false, true] {
            var disturbed = ordinary
            let from = dragging ? start : CGPoint(x: still.point.x - 90, y: still.point.y)
            let end = dragging ? still.point : CGPoint(x: still.point.x + 10, y: still.point.y)
            disturbed.sample(pointer: from, fileDrag: dragging, time: 4.36, in: p)
            disturbed.sample(pointer: end, fileDrag: dragging, time: 4.4, in: p)
            let moved = (0..<8).filter {
                disturbed.pose(id: $0, time: 4.8, in: p)!.point != ordinary.pose(id: $0, time: 4.8, in: p)!.point
            }
            assert((1...2).contains(moved.count))
            assert(moved.contains(0))
            for id in moved {
                let escaping = disturbed.pose(id: id, time: 4.8, in: p)!
                assert(!escaping.perched && p.overlayFrame.contains(escaping.point))
            }
            disturbed.sample(pointer: end, fileDrag: dragging, time: 6.5, in: p)
            assert(disturbed.pose(id: 0, time: 7, in: p)!.point != ordinary.pose(id: 0, time: 7, in: p)!.point)
            disturbed.sample(pointer: CGPoint(x: center.x + 350, y: center.y + 200),
                             fileDrag: false, time: 7.1, in: p)
            assert(disturbed.pose(id: 0, time: 8.5, in: p)!.point == ordinary.pose(id: 0, time: 8.5, in: p)!.point)
        }
    }

    static func checkBundleRemoval() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let trash = root.appendingPathComponent(".Trash")
        assert(AppRemovalMonitor.isInTrash(trash.appendingPathComponent("folder/trashfly.app"), roots: [trash]))
        assert(!AppRemovalMonitor.isInTrash(root.appendingPathComponent(".Trash-backup/trashfly.app"), roots: [trash]))
        let original = root.appendingPathComponent("trashfly.app")
        let renamed = root.appendingPathComponent("renamed.app")
        try fm.createDirectory(at: original, withIntermediateDirectories: false)
        var removal: AppRemovalMonitor.Removal?
        let monitor = AppRemovalMonitor(bundleURL: original) { removal = $0 }
        assert(monitor != nil)
        try withExtendedLifetime(monitor) {
            try fm.moveItem(at: original, to: renamed)
            // Replacing/deleting a different bundle at the old path must not stop this copy.
            try fm.createDirectory(at: original, withIntermediateDirectories: false)
            try fm.removeItem(at: original)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            assert(removal == nil)
            try fm.removeItem(at: renamed)
            let deadline = Date().addingTimeInterval(2)
            while removal == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            assert(removal == .disappeared)
        }
    }

    static func main() throws {
        try checkBundleRemoval()
        for (items, flies) in [(0,0), (1,1), (2,2), (3,2), (4,3), (7,3), (16,5), (127,7), (128,8), (Int.max,8)] {
            precondition(population(for: items) == flies)
        }
        let event = FinderTrash.countEvent(to: .init(bundleIdentifier: "com.apple.finder"))!
        assert(event.eventID == kAECountElements)
        assert(event.paramDescriptor(forKeyword: keyAEObjectClass)?.typeCodeValue == cObject)
        let specifier = event.paramDescriptor(forKeyword: keyDirectObject)!
        assert(specifier.descriptorType == typeObjectSpecifier)
        assert(specifier.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == 0x74727368)

        let screens = [CGRect(x: 0, y: 0, width: 1512, height: 982),
                       CGRect(x: -1920, y: -120, width: 1920, height: 1080)]
        for edge: DockPlacement.Edge in [.left, .right, .bottom] {
            let icon = CGRect(x: -200, y: 878, width: 54, height: 54)
            let p = DockPlacement.locate(icon: icon, edge: edge, screens: screens, primaryHeight: 982)!
            checkInteractions(in: p)
            assert(p.icon.minY == 50 && p.screen.minX == -1920)
            assert(p.screen.contains(p.overlayFrame))
            assert(p.overlayFrame.contains(CGPoint(x: p.icon.midX, y: p.icon.midY)))
            assert(p.icon.contains(p.visibilityProbe) && !p.overlayFrame.contains(p.visibilityProbe))
            let middle = p.icon.insetBy(dx: p.icon.width * 0.25, dy: p.icon.height * 0.3)
            for id in 0..<8 {
                var middleFrames = 0
                var stillFrames = 0
                var hasTakenOff = false
                var previous = FlyPath.pose(id: id, time: -1.0 / 24, in: p)
                for tick in 0..<960 {
                    let pose = FlyPath.pose(id: id, time: Double(tick) / 24, in: p)
                    assert(p.overlayFrame.contains(pose.point))
                    assert(hypot(pose.point.x - previous.point.x, pose.point.y - previous.point.y) < 18)
                    if !pose.perched && middle.contains(pose.point) { middleFrames += 1 }
                    if pose.perched {
                        assert(pose.point.y > p.icon.midY)
                        if previous.perched {
                            assert(previous.point == pose.point)
                            stillFrames += 1
                        }
                    } else if previous.perched { hasTakenOff = true }
                    previous = pose
                }
                assert(middleFrames > 24 && stillFrames >= 24 && hasTakenOff)
            }
        }
        assert(DockPlacement.locate(icon: .zero, edge: .bottom, screens: screens, primaryHeight: 982) == nil)
        assert(DockPlacement.locate(icon: CGRect(x: 4000, y: 0, width: 48, height: 48), edge: .right,
                                    screens: screens, primaryHeight: 982) == nil)
        func sprite(wings: Bool) -> Data {
            let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            FlyArt.draw(at: CGPoint(x: 16, y: 16), pixel: 1, wings: wings, facingRight: true)
            NSGraphicsContext.restoreGraphicsState()
            return Data(bytes: context.data!, count: 32 * 128)
        }
        let open = sprite(wings: true), shut = sprite(wings: false)
        assert(open != shut && open.contains(255) && shut.contains(255))
        print("Passed sprite rendering, population, Finder event, multi-display placement, visibility probe, center flight, landing, takeoff, arrivals and pointer interaction checks.")
    }
}
