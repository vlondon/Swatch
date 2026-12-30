import ArgumentParser
import Foundation

struct ProjectContext {
    /// Directory containing the workspace/project.
    let directory: URL
    /// `["-workspace", "Foo.xcworkspace"]` or `["-project", "Foo.xcodeproj"]`.
    let containerArguments: [String]
    let containerName: String
    let scheme: String
    let destination: String
    let testsBundle: String
    let testSuffix: String

    static func resolve(
        projectDir: String,
        scheme: String?,
        destination: String?,
        testsBundle: String?,
        testSuffix: String
    ) throws -> ProjectContext {
        let expandedPath = (projectDir as NSString).expandingTildeInPath
        let directory = URL(fileURLWithPath: expandedPath).standardizedFileURL

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ValidationError("Project directory does not exist: \(directory.path)")
        }

        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        let containerArguments: [String]
        let containerName: String
        if let workspace = contents.first(where: { $0.hasSuffix(".xcworkspace") }) {
            containerArguments = ["-workspace", workspace]
            containerName = workspace
        } else if let project = contents.first(where: { $0.hasSuffix(".xcodeproj") }) {
            containerArguments = ["-project", project]
            containerName = project
        } else {
            throw ValidationError("No .xcworkspace or .xcodeproj found in \(directory.path)")
        }

        let resolvedScheme = scheme ?? (containerName as NSString).deletingPathExtension
        return ProjectContext(
            directory: directory,
            containerArguments: containerArguments,
            containerName: containerName,
            scheme: resolvedScheme,
            destination: destination ?? Simulator.defaultDestination(),
            testsBundle: testsBundle ?? "\(resolvedScheme)Tests",
            testSuffix: testSuffix
        )
    }
}

enum Simulator {
    /// Picks the newest available iPhone simulator via `simctl`, falling back to a name-based destination.
    static func defaultDestination() -> String {
        let fallback = "platform=iOS Simulator,name=iPhone 17"

        guard let data = capture("/usr/bin/xcrun", ["simctl", "list", "devices", "available", "-j"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimes = json["devices"] as? [String: [[String: Any]]] else {
            return fallback
        }

        // Runtime keys look like "com.apple.CoreSimulator.SimRuntime.iOS-26-0".
        let iOSRuntimes = runtimes.keys
            .compactMap { key -> (key: String, version: [Int])? in
                guard let range = key.range(of: "SimRuntime.iOS-") else { return nil }
                let version = key[range.upperBound...].split(separator: "-").compactMap { Int($0) }
                return version.isEmpty ? nil : (key, version)
            }
            .sorted { $0.version.lexicographicallyPrecedes($1.version) }

        for runtime in iOSRuntimes.reversed() {
            guard let devices = runtimes[runtime.key] else { continue }
            let iPhones = devices.filter { ($0["name"] as? String)?.hasPrefix("iPhone") == true }
            if let device = iPhones.last ?? devices.last,
               let udid = device["udid"] as? String,
               let name = device["name"] as? String {
                print("Using simulator: \(name) (iOS \(runtime.version.map(String.init).joined(separator: ".")))")
                return "platform=iOS Simulator,id=\(udid)"
            }
        }

        return fallback
    }

    private static func capture(_ launchPath: String, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}
