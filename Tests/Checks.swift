import AppKit
import Carbon

@main
enum Checks {
    static func main() {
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
        print("Passed sprite rendering, population, Finder event, multi-display placement, visibility probe, center flight, landing and takeoff checks.")
    }
}
