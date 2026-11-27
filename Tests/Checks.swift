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
            assert(!p.overlayFrame.contains(CGPoint(x: p.icon.midX, y: p.icon.midY)))
            for id in 0..<8 {
                for tick in 0..<240 {
                    let offset = FlyPath.position(id: id, time: Double(tick) / 24)
                    assert(p.overlayFrame.contains(FlyPath.point(offset: offset, in: p)))
                }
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
        print("Passed sprite rendering, population, Finder event, multi-display placement, click-through probe and flight path checks.")
    }
}
