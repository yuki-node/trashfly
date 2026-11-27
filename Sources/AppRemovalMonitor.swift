import Foundation
import Darwin

/// Follow this bundle's directory vnode so an ordinary rename or a replacement at its old
/// path cannot be mistaken for this particular copy being in the Trash.
final class AppRemovalMonitor {
    private let source: DispatchSourceFileSystemObject

    init?(bundleURL: URL, onRemoval: @escaping () -> Void) {
        let fd = open(bundleURL.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let volume = try? bundleURL.resourceValues(forKeys: [.volumeURLKey]).volume
        let homeTrash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        let volumeTrash = volume?.appendingPathComponent(".Trashes/\(getuid())")
        let roots = [homeTrash, volumeTrash].compactMap { $0?.resolvingSymlinksInPath().standardizedFileURL }
        let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                                eventMask: [.rename, .delete, .revoke], queue: .main)
        source = events
        events.setCancelHandler { close(fd) }
        events.setEventHandler { [weak self] in
            guard let self else { return }
            if !self.source.data.intersection([.delete, .revoke]).isEmpty {
                self.source.cancel()
                onRemoval()
                return
            }
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &path) == 0 else { return }
            let url = URL(fileURLWithPath: String(cString: path))
            guard Self.isInTrash(url, roots: roots) else { return }
            self.source.cancel()
            onRemoval()
        }
        events.activate()
    }

    static func isInTrash(_ url: URL, roots: [URL]) -> Bool {
        let components = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return roots.contains { components.count > $0.pathComponents.count && components.starts(with: $0.pathComponents) }
    }

    deinit { source.cancel() }
}
