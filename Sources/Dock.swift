import AppKit
import ApplicationServices

struct DockPlacement: Equatable {
    enum Edge { case bottom, left, right }
    let icon: CGRect
    let screen: CGRect
    let edge: Edge

    // AX uses a global coordinate system with the origin at the primary screen's top left.
    static func locate(icon: CGRect, edge: Edge, screens: [CGRect], primaryHeight: CGFloat) -> Self? {
        guard icon.width > 2, icon.height > 2,
              let screen = screens.first(where: { $0.contains(CGPoint(x: icon.midX, y: icon.midY)) }) else {
            return nil
        }
        func flip(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        }
        return Self(icon: flip(icon), screen: flip(screen), edge: edge)
    }
    // Leave the center of the icon outside our window so the AX visibility probe always
    // sees the underlying desktop, even on systems that hit-test transparent windows.
    var overlayFrame: CGRect {
        var frame = icon.insetBy(dx: -165, dy: -165)
        switch edge {
        case .bottom:
            let y = ceil(icon.midY) + 1
            frame = CGRect(x: frame.minX, y: y, width: frame.width, height: frame.maxY - y)
        case .left:
            let x = ceil(icon.midX) + 1
            frame = CGRect(x: x, y: frame.minY, width: frame.maxX - x, height: frame.height)
        case .right:
            frame.size.width = floor(icon.midX) - 1 - frame.minX
        }
        return frame.intersection(screen).integral
    }

}

// Confined to a serial queue. The cached AX element is invalidated on Dock restart.
final class DockLocator {
    private var pid: pid_t = 0
    private var trash: AXUIElement?

    private func attribute(_ element: AXUIElement, _ key: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key, &value) == .success else { return nil }
        return value
    }

    private func findTrash(in root: AXUIElement) -> AXUIElement? {
        let lists = attribute(root, kAXChildrenAttribute as CFString) as? [AXUIElement] ?? []
        for list in lists {
            let items = attribute(list, kAXChildrenAttribute as CFString) as? [AXUIElement] ?? []
            for item in items where attribute(item, kAXSubroleAttribute as CFString) as? String == kAXTrashDockItemSubrole {
                return item
            }
        }
        return nil
    }

    func placement(screens: [CGRect], primaryHeight: CGFloat) -> DockPlacement? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            trash = nil
            return nil
        }
        if pid != dock.processIdentifier { pid = dock.processIdentifier; trash = nil }
        if trash == nil {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.25)
            trash = findTrash(in: app)
        }
        guard let item = trash else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard let pos = attribute(item, kAXPositionAttribute as CFString),
              let dim = attribute(item, kAXSizeAttribute as CFString),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(dim) == AXValueGetTypeID(),
              AXValueGetValue(pos as! AXValue, .cgPoint, &origin),
              AXValueGetValue(dim as! AXValue, .cgSize, &size) else {
            trash = nil
            return nil
        }
        let icon = CGRect(origin: origin, size: size)
        // Dock can retain an AX frame while hidden or covered by a full-screen app.
        // Only test the owner of the element at the icon center.
        var hit: AXUIElement?
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        guard AXUIElementCopyElementAtPosition(system, Float(icon.midX), Float(icon.midY), &hit) == .success,
              let hit else { return nil }
        var owner: pid_t = 0
        guard AXUIElementGetPid(hit, &owner) == .success, owner == pid else { return nil }
        let orientation = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String
        let edge: DockPlacement.Edge
        switch orientation {
        case "left": edge = .left
        case "right": edge = .right
        default: edge = .bottom
        }
        return DockPlacement.locate(icon: icon, edge: edge, screens: screens, primaryHeight: primaryHeight)
    }
}
