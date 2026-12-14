import AppzFoundation
import CoreFoundation
import Foundation

public enum PreferenceValueType: Sendable {
    case int
    case bool

    public var defaultsFlag: String {
        switch self {
        case .int: "-int"
        case .bool: "-bool"
        }
    }
}

public protocol PreferenceBackend: Sendable {
    func read(domain: String, key: String, currentHost: Bool) -> String?
    func write(
        domain: String,
        key: String,
        value: String,
        valueType: PreferenceValueType,
        currentHost: Bool
    ) -> Bool
    func delete(domain: String, key: String, currentHost: Bool) -> Bool
}

/// #25: single bool normalization shared by PreferenceBackend + NativeTrackpadPreferenceGuard.
func normalizedPreferenceBool(_ value: String) -> Bool? {
    switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "1", "true", "yes": true
    case "0", "false", "no": false
    default: nil
    }
}

public extension PreferenceBackend {
    func read(domain: String, key: String) -> String? {
        read(domain: domain, key: key, currentHost: false)
    }

    func write(
        domain: String,
        key: String,
        value: String,
        valueType: PreferenceValueType
    ) -> Bool {
        write(domain: domain, key: key, value: value, valueType: valueType, currentHost: false)
    }

    func delete(domain: String, key: String) -> Bool {
        delete(domain: domain, key: key, currentHost: false)
    }
}

public final class DefaultsCLIBackend: PreferenceBackend, @unchecked Sendable {
    private let runner: ProcessRunning

    public init(runner: ProcessRunning = SystemProcessRunner.shared) {
        self.runner = runner
    }

    public func read(domain: String, key: String, currentHost: Bool) -> String? {
        var args = ["read", domain, key]
        if currentHost {
            args.insert("-currentHost", at: 0)
        }
        let result = runner.run(executable: "/usr/bin/defaults", arguments: args, timeout: 3.0)
        guard result.status == 0 else {
            return nil
        }
        let trimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func write(
        domain: String,
        key: String,
        value: String,
        valueType: PreferenceValueType,
        currentHost: Bool
    ) -> Bool {
        var args = ["write", domain, key, valueType.defaultsFlag, value]
        if currentHost {
            args.insert("-currentHost", at: 0)
        }
        let result = runner.run(executable: "/usr/bin/defaults", arguments: args, timeout: 3.0)
        return result.status == 0
    }

    public func delete(domain: String, key: String, currentHost: Bool) -> Bool {
        var args = ["delete", domain, key]
        if currentHost {
            args.insert("-currentHost", at: 0)
        }
        let result = runner.run(executable: "/usr/bin/defaults", arguments: args, timeout: 3.0)
        return result.status == 0
    }
}

public final class CFPreferencesBackend: PreferenceBackend, @unchecked Sendable {
    private let fallbackBackend: PreferenceBackend?

    public init(fallbackBackend: PreferenceBackend? = DefaultsCLIBackend()) {
        self.fallbackBackend = fallbackBackend
    }

    public func read(domain: String, key: String, currentHost: Bool) -> String? {
        let appID = cfApplicationID(for: domain)
        let host = cfHost(for: currentHost)
        guard let cfValue = CFPreferencesCopyValue(key as CFString, appID, kCFPreferencesCurrentUser, host) else {
            return nil
        }
        return stringRepresentation(of: cfValue)
    }

    public func write(
        domain: String,
        key: String,
        value: String,
        valueType: PreferenceValueType,
        currentHost: Bool
    ) -> Bool {
        let appID = cfApplicationID(for: domain)
        let host = cfHost(for: currentHost)

        let cfValue: CFPropertyList?
        switch valueType {
        case .int:
            if let intVal = Int(value) {
                cfValue = NSNumber(value: intVal)
            } else {
                cfValue = nil
            }
        case .bool:
            let isTrue = (value == "1" || value.lowercased() == "true" || value.lowercased() == "yes")
            cfValue = isTrue ? kCFBooleanTrue : kCFBooleanFalse
        }

        guard let propertyValue = cfValue else {
            return false
        }

        CFPreferencesSetValue(key as CFString, propertyValue, appID, kCFPreferencesCurrentUser, host)
        let syncSuccess = CFPreferencesSynchronize(appID, kCFPreferencesCurrentUser, host)

        if syncSuccess, let readBack = read(domain: domain, key: key, currentHost: currentHost) {
            let matches: Bool = switch valueType {
            case .int:
                readBack == value
            case .bool:
                normalizedPreferenceBool(readBack) == normalizedPreferenceBool(value)
            }
            if matches {
                return true
            }
        }

        if let fallback = fallbackBackend {
            return fallback.write(
                domain: domain,
                key: key,
                value: value,
                valueType: valueType,
                currentHost: currentHost
            )
        }
        return false
    }

    public func delete(domain: String, key: String, currentHost: Bool) -> Bool {
        let appID = cfApplicationID(for: domain)
        let host = cfHost(for: currentHost)

        CFPreferencesSetValue(key as CFString, nil, appID, kCFPreferencesCurrentUser, host)
        let syncSuccess = CFPreferencesSynchronize(appID, kCFPreferencesCurrentUser, host)

        if syncSuccess, read(domain: domain, key: key, currentHost: currentHost) == nil {
            return true
        }

        if let fallback = fallbackBackend {
            return fallback.delete(domain: domain, key: key, currentHost: currentHost)
        }
        return false
    }

    private func cfApplicationID(for domain: String) -> CFString {
        if domain == "NSGlobalDomain" || domain == ".GlobalPreferences" {
            return kCFPreferencesAnyApplication
        }
        return domain as CFString
    }

    private func cfHost(for currentHost: Bool) -> CFString {
        currentHost ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost
    }

    private func stringRepresentation(of cfValue: CFPropertyList) -> String {
        if CFGetTypeID(cfValue) == CFBooleanGetTypeID(), let num = cfValue as? NSNumber {
            return num.boolValue ? "1" : "0"
        }
        if let str = cfValue as? String {
            return str
        }
        if let num = cfValue as? NSNumber {
            return num.stringValue
        }
        return String(describing: cfValue)
    }

}
