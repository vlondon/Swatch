import CoreServices
import Foundation

/// Recursive directory watcher built on FSEvents — one stream for the whole tree,
/// so files added after startup are picked up automatically.
final class SourceWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private let root: URL
    private let queue = DispatchQueue(label: "swatch.fsevents")
    private let onChange: @Sendable (String) -> Void

    init(root: URL, onChange: @escaping @Sendable (String) -> Void) {
        self.root = root
        self.onChange = onChange
    }

    func start() {
        var context = FSEventStreamContext(
            version: 0,
            info: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, count, eventPaths, flagsPointer, _ in
            guard let info else { return }
            let watcher = Unmanaged<SourceWatcher>.fromOpaque(info).takeUnretainedValue()
            guard let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] else { return }
            for index in 0..<count {
                let flags = flagsPointer[index]
                guard flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsFile) != 0 else { continue }
                watcher.onChange(paths[index])
            }
        }

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            [root.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.3,
            FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
            )
        ) else {
            fputs("swatch: failed to create FSEvents stream for \(root.path)\n", stderr)
            exit(1)
        }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
