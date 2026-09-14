import Foundation
import MacMouseCore

enum NativeTrackpadPreferenceGuard {
    enum ValueType {
        case int
        case bool

        var defaultsFlag: String {
            switch self {
            case .int: "-int"
            case .bool: "-bool"
            }
        }
    }

    struct PreferenceWrite {
        var domain: String
        var key: String
        var valueType: ValueType
        var disabledValue: String
        var restoredFallbackValue: String
        var currentHost: Bool = false

        var backupKey: String {
            let scope = currentHost ? "currentHost" : "global"
            return "TapMouse.nativePreferenceBackup.\(scope).\(domain).\(key)"
        }
    }

    struct PreferenceGroup {
        var name: String
        var gestures: [TrackpadGestureID]
        var writes: [PreferenceWrite]
    }

    static func sync(with settings: TrackpadSettings) {
        DispatchQueue.global(qos: .utility).async {
            var didWrite = false

            for group in preferenceGroups {
                let shouldDisableNative = group.gestures.contains { gesture in
                    settings.mapping(for: gesture)?.suppressesNativeDefault == true
                }
                didWrite = sync(group, disableNative: shouldDisableNative) || didWrite
            }

            if didWrite {
                logCurrentValues()
            }
        }
    }

    private static func sync(_ group: PreferenceGroup, disableNative: Bool) -> Bool {
        var didWrite = false

        for write in group.writes {
            if disableNative {
                rememberCurrentValueIfNeeded(for: write)
                didWrite = writeValue(write.disabledValue, for: write, groupName: group.name, mode: "disable") || didWrite
            } else {
                let value = restoredValue(for: write)
                didWrite = writeValue(value, for: write, groupName: group.name, mode: "restore") || didWrite
            }
        }

        return didWrite
    }

    @discardableResult
    private static func writeValue(
        _ value: String,
        for write: PreferenceWrite,
        groupName: String,
        mode: String
    ) -> Bool {
        if currentValueMatches(value, for: write) {
            TapMouseFileLog.shared.write("Native gesture \(mode): \(groupName) \(write.domain) \(write.key) already \(value)")
            return false
        }

        let command = defaultsWriteCommand(for: write, value: value)
        let status = run(command)
        TapMouseFileLog.shared.write("Native gesture \(mode): \(groupName) \(write.domain) \(write.key)=\(value) status=\(status)")
        return status == 0
    }

    private static func currentValueMatches(_ expected: String, for write: PreferenceWrite) -> Bool {
        let current = output(from: defaultsReadCommand(for: write))
        switch write.valueType {
        case .int:
            return current == expected
        case .bool:
            return normalizedBool(current) == normalizedBool(expected)
        }
    }

    private static func normalizedBool(_ value: String) -> Bool? {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes":
            true
        case "0", "false", "no":
            false
        default:
            nil
        }
    }

    private static func rememberCurrentValueIfNeeded(for write: PreferenceWrite) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: write.backupKey) == nil else {
            return
        }

        let value = output(from: defaultsReadCommand(for: write))
        guard !value.isEmpty, !value.contains("does not exist") else {
            return
        }
        defaults.set(value, forKey: write.backupKey)
    }

    private static func restoredValue(for write: PreferenceWrite) -> String {
        UserDefaults.standard.string(forKey: write.backupKey) ?? write.restoredFallbackValue
    }

    private static func defaultsWriteCommand(for write: PreferenceWrite, value: String) -> [String] {
        var command = ["/usr/bin/defaults"]
        if write.currentHost {
            command.append("-currentHost")
        }
        command.append(contentsOf: ["write", write.domain, write.key, write.valueType.defaultsFlag, value])
        return command
    }

    private static func defaultsReadCommand(for write: PreferenceWrite) -> [String] {
        var command = ["/usr/bin/defaults"]
        if write.currentHost {
            command.append("-currentHost")
        }
        command.append(contentsOf: ["read", write.domain, write.key])
        return command
    }

    private static func logCurrentValues() {
        for group in preferenceGroups {
            for write in group.writes {
                let value = output(from: defaultsReadCommand(for: write))
                TapMouseFileLog.shared.write("Native gesture pref \(group.name) \(write.domain) \(write.key) => \(value)")
            }
        }
    }

    @discardableResult
    private static func run(_ arguments: [String]) -> Int32 {
        guard let executable = arguments.first else {
            return -1
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = Array(arguments.dropFirst())
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            TapMouseFileLog.shared.write("Native preference command failed: \(arguments.joined(separator: " ")) - \(error.localizedDescription)")
            return -1
        }
    }

    private static func output(from arguments: [String]) -> String {
        guard let executable = arguments.first else {
            return "<missing executable>"
        }

        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = Array(arguments.dropFirst())
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            {
                return text
            }
            return "<empty>"
        } catch {
            return error.localizedDescription
        }
    }
}
