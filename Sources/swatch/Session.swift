import Foundation

/// Coordinates the watcher, debounce, keyboard input, and test runs.
/// All mutable state is confined to the main queue.
final class Session: @unchecked Sendable {
    private static let excludedPathComponents: Set<String> = [
        ".git", ".build", ".swiftpm", "DerivedData", "Pods", "Carthage", "node_modules", "xcuserdata",
    ]

    private let context: ProjectContext
    private let watchRoot: URL
    private let debounceInterval: Double
    private let autoRun: Bool
    private let runner: TestRunner

    private var watcher: SourceWatcher?
    private var signalSources: [DispatchSourceSignal] = []
    private var pendingFiles: Set<String> = []
    private var debounceWork: DispatchWorkItem?
    private var isRunning = false

    init(context: ProjectContext, watchRoot: URL, debounceInterval: Double, autoRun: Bool) {
        self.context = context
        self.watchRoot = watchRoot
        self.debounceInterval = debounceInterval
        self.autoRun = autoRun
        self.runner = TestRunner(context: context)
    }

    func start() {
        print("""

        Swatch is watching \(watchRoot.path)
          container:   \(context.containerName)
          scheme:      \(context.scheme)
          tests:       \(context.testsBundle) (Foo.swift -> Foo\(context.testSuffix))
          destination: \(context.destination)
          trigger:     \(autoRun ? "auto-run \(debounceInterval)s after save" : "manual — press return in this window to run tests for changed files")

        Keys: return = run changed tests now · a = run full suite · q = quit
        From Xcode: bind a Behavior to `pkill -USR1 -x swatch` to run changed tests \
        without leaving Xcode (-USR2 for the full suite) — see README.

        """)

        let watcher = SourceWatcher(root: watchRoot) { [weak self] path in
            DispatchQueue.main.async {
                self?.fileChanged(path)
            }
        }
        watcher.start()
        self.watcher = watcher

        startKeyboardListener()
        startSignalListeners()
    }

    /// SIGUSR1 = run changed tests, SIGUSR2 = run the full suite.
    /// Lets an Xcode Behavior (custom keyboard shortcut running `pkill -USR1 -x swatch`)
    /// trigger runs without leaving Xcode.
    private func startSignalListeners() {
        for (signalNumber, action) in [(SIGUSR1, self.runPendingTests), (SIGUSR2, self.runFullSuite)] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler(handler: action)
            source.resume()
            signalSources.append(source)
        }
    }

    // MARK: - File changes

    private func fileChanged(_ path: String) {
        guard path.hasSuffix(".swift") else { return }
        let components = Set(URL(fileURLWithPath: path).pathComponents)
        guard components.isDisjoint(with: Self.excludedPathComponents) else { return }
        guard FileManager.default.fileExists(atPath: path) else { return }

        let isNew = pendingFiles.insert(path).inserted
        if isNew {
            print("Changed: \((path as NSString).lastPathComponent)")
        }

        if autoRun {
            scheduleRun()
        }
    }

    private func scheduleRun() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.runPendingTests()
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    // MARK: - Test runs

    private func runPendingTests() {
        debounceWork?.cancel()
        debounceWork = nil

        guard !isRunning else { return } // changed files stay pending; re-scheduled after the run
        guard !pendingFiles.isEmpty else {
            print("No files changed — nothing to test. (Press \"a\" to run the full suite.)")
            return
        }

        let files = pendingFiles
        pendingFiles = []

        let identifiers = testIdentifiers(for: files)
        guard !identifiers.isEmpty else {
            print("No matching \(context.testSuffix) classes found for the changed files — skipping run.")
            return
        }

        run(identifiers: identifiers, label: identifiers.map { $0.components(separatedBy: "/").last ?? $0 }.sorted().joined(separator: ", "))
    }

    private func runFullSuite() {
        guard !isRunning else {
            print("A test run is already in progress.")
            return
        }
        pendingFiles = []
        run(identifiers: [], label: "full suite")
    }

    private func run(identifiers: [String], label: String) {
        isRunning = true
        Notifier.notify("Running tests: \(label)")

        runner.run(onlyTesting: identifiers) { [weak self] succeeded in
            guard let self else { return }
            self.isRunning = false

            let verdict = succeeded ? "✅ Tests passed" : "❌ Tests FAILED"
            print("\n\(verdict) (\(label))\n")
            Notifier.notify("\(verdict): \(label)")

            if !self.pendingFiles.isEmpty && self.autoRun {
                self.scheduleRun()
            }
        }
    }

    /// Maps changed source files to test identifiers, keeping only classes whose
    /// test file actually exists somewhere in the project.
    private func testIdentifiers(for files: Set<String>) -> [String] {
        let knownFiles = swiftFileBaseNames()
        var identifiers = Set<String>()

        for path in files {
            let baseName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let testClass = baseName.hasSuffix(context.testSuffix) ? baseName : baseName + context.testSuffix
            if knownFiles.contains(testClass) {
                identifiers.insert("\(context.testsBundle)/\(testClass)")
            } else {
                print("No test file named \(testClass).swift — skipping \(baseName).swift")
            }
        }

        return Array(identifiers)
    }

    private func swiftFileBaseNames() -> Set<String> {
        var names = Set<String>()
        let enumerator = FileManager.default.enumerator(
            at: context.directory,
            includingPropertiesForKeys: nil,
            options: [.skipsPackageDescendants]
        )
        while let url = enumerator?.nextObject() as? URL {
            if Self.excludedPathComponents.contains(url.lastPathComponent) {
                enumerator?.skipDescendants()
                continue
            }
            if url.pathExtension == "swift" {
                names.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        return names
    }

    // MARK: - Keyboard

    private func startKeyboardListener() {
        Thread.detachNewThread { [weak self] in
            while let line = readLine(strippingNewline: true) {
                DispatchQueue.main.async {
                    self?.handleInput(line.trimmingCharacters(in: .whitespaces).lowercased())
                }
            }
        }
    }

    private func handleInput(_ input: String) {
        switch input {
        case "":
            if pendingFiles.isEmpty {
                runFullSuite()
            } else {
                runPendingTests()
            }
        case "a":
            runFullSuite()
        case "q":
            print("Bye!")
            exit(0)
        default:
            print("Keys: return = run changed tests now · a = run full suite · q = quit")
        }
    }
}
