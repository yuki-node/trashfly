import Foundation
import Darwin

/// Follow this bundle's directory vnode so an ordinary rename or a replacement at its old
/// path cannot be mistaken for this particular copy being in the Trash.
final class AppRemovalMonitor {
    enum Removal { case trashed, disappeared }
    private let source: DispatchSourceFileSystemObject

    private var trackedPath: URL? {
        guard !source.isCancelled else { return nil }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(source.handle, F_GETPATH, &path) == 0 else { return nil }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }

    init?(bundleURL: URL, onRemoval: @escaping (Removal) -> Void) {
        let fd = open(bundleURL.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let roots = Self.trashRoots(for: bundleURL)
        let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                                eventMask: [.rename, .delete, .revoke], queue: .main)
        source = events
        events.setCancelHandler { close(fd) }
        events.setEventHandler { [weak self] in
            guard let self else { return }
            if !self.source.data.intersection([.delete, .revoke]).isEmpty {
                self.source.cancel()
                onRemoval(.disappeared)
            } else if let url = self.trackedPath, Self.isInTrash(url, roots: roots) {
                self.source.cancel()
                onRemoval(.trashed)
            }
        }
        events.activate()
    }

    static func trashRoots(for url: URL) -> [URL] {
        let volume = try? url.resourceValues(forKeys: [.volumeURLKey]).volume
        let homeTrash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        let volumeTrash = volume?.appendingPathComponent(".Trashes/\(getuid())")
        return [homeTrash, volumeTrash].compactMap { $0?.resolvingSymlinksInPath().standardizedFileURL }
    }

    static func isInTrash(_ url: URL, roots: [URL]) -> Bool {
        let components = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return roots.contains { components.count > $0.pathComponents.count && components.starts(with: $0.pathComponents) }
    }

    deinit { source.cancel() }
}
