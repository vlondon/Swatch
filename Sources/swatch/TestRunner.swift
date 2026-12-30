import Foundation

final class TestRunner: @unchecked Sendable {
    private let context: ProjectContext

    init(context: ProjectContext) {
        self.context = context
    }

    /// Runs `xcodebuild test`, limited to the given test identifiers (empty = full suite).
    /// Output streams straight to the terminal. `completion` is called on the main queue.
    func run(onlyTesting identifiers: [String], completion: @escaping @Sendable (Bool) -> Void) {
        var arguments = ["xcodebuild", "test"]
        arguments += context.containerArguments
        arguments += ["-scheme", context.scheme, "-destination", context.destination]
        arguments += identifiers.sorted().map { "-only-testing:\($0)" }

        print("\n▶ xcrun \(arguments.joined(separator: " "))\n")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = arguments
        process.currentDirectoryURL = context.directory
        process.terminationHandler = { process in
            let succeeded = process.terminationStatus == 0
            DispatchQueue.main.async {
                completion(succeeded)
            }
        }

        do {
            try process.run()
        } catch {
            print("swatch: failed to launch xcodebuild: \(error.localizedDescription)")
            DispatchQueue.main.async {
                completion(false)
            }
        }
    }
}

enum Notifier {
    static func notify(_ message: String) {
        let escaped = message.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display notification \"\(escaped)\" with title \"Swatch\""
        _ = try? Process.run(
            URL(fileURLWithPath: "/usr/bin/osascript"),
            arguments: ["-e", script]
        )
    }
}
