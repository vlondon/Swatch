import ArgumentParser
import Foundation

@main
struct SwatchCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "swatch",
        abstract: "Watch Swift sources and re-run only the unit tests for the files that changed.",
        discussion: """
            Swatch watches a project directory for saved .swift files and maps each changed \
            file to its test class by naming convention (Foo.swift -> FooTests). Press return \
            to run `xcodebuild test` limited to those classes, "a" + return to run the full \
            test suite, and "q" + return to quit. With --auto, tests also run automatically \
            a few seconds after each save.
            """
    )

    @Argument(help: "Path to the directory containing the .xcworkspace or .xcodeproj. Defaults to the current directory.")
    var projectDir: String = "."

    @Option(help: "Scheme to test. Defaults to the workspace/project name.")
    var scheme: String?

    @Option(help: "xcodebuild destination. Defaults to the newest available iPhone simulator.")
    var destination: String?

    @Option(help: "Name of the unit-test bundle. Defaults to '<scheme>Tests'.")
    var testsBundle: String?

    @Option(help: "Suffix mapping a source file to its test class (Foo.swift -> Foo<suffix>).")
    var testSuffix: String = "Tests"

    @Option(help: "Subdirectory to watch, relative to the project directory. Defaults to the whole project directory.")
    var watchPath: String?

    @Option(help: "Seconds to wait after the last file change before running tests (with --auto).")
    var debounce: Double = 2.0

    @Flag(help: "Run tests automatically after each save (debounced). Default is manual: run on return.")
    var auto = false

    func run() throws {
        setbuf(stdout, nil) // keep output live when piped or redirected

        let context = try ProjectContext.resolve(
            projectDir: projectDir,
            scheme: scheme,
            destination: destination,
            testsBundle: testsBundle,
            testSuffix: testSuffix
        )

        let watchRoot: URL
        if let watchPath {
            watchRoot = context.directory.appendingPathComponent(watchPath)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: watchRoot.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw ValidationError("Watch path is not a directory: \(watchRoot.path)")
            }
        } else {
            watchRoot = context.directory
        }

        let session = Session(
            context: context,
            watchRoot: watchRoot,
            debounceInterval: debounce,
            autoRun: auto
        )
        session.start()

        dispatchMain()
    }
}
