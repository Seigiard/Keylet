import Carbon
import IOKit.hid
import IOKit.hidsystem

struct Layout: Identifiable {
    let source: TISInputSource
    let id: String
    let name: String

    static func property(_ source: TISInputSource, _ key: CFString) -> String {
        guard let value = TISGetInputSourceProperty(source, key) else { return "" }
        return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }

    static var current: String {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return "" }
        return property(source, kTISPropertyInputSourceID)
    }

    static func available() -> [Layout] {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable as String: true,
            kTISPropertyInputSourceIsEnabled as String: true
        ]
        let sources = TISCreateInputSourceList(filter as CFDictionary, false).takeRetainedValue()
        return (sources as? [TISInputSource] ?? []).map {
            Layout(source: $0, id: property($0, kTISPropertyInputSourceID),
                   name: property($0, kTISPropertyLocalizedName))
        }
    }
}

final class Devices {
    typealias Map = [[String: UInt64]]
    struct Device {
        let id: UInt64
        let read: () throws -> Map
        let write: (Map) -> Bool
    }

    typealias Reader = () -> [Device]?
    private let makeReader: () -> Reader
    private let defaults: UserDefaults
    private let src = "HIDKeyboardModifierMappingSrc"
    private let dst = "HIDKeyboardModifierMappingDst"
    private let caps: UInt64 = 0x700000039
    private let f18: UInt64 = 0x70000006d
    private struct Snapshot: Codable, Equatable {
        let original: Map
        let applied: Map
    }

    // A force quit leaves mappings on the keyboard until it disconnects.
    private var saved: [UInt64: Snapshot]

    init(defaults: UserDefaults = .standard, makeReader: @escaping () -> Reader = Devices.systemReader) {
        self.defaults = defaults
        self.makeReader = makeReader
        saved = defaults.data(forKey: "keyboards")
            .flatMap { try? JSONDecoder().decode([UInt64: Snapshot].self, from: $0) } ?? [:]
    }

    private func remember(_ value: Snapshot?, for id: UInt64) {
        guard saved[id] != value else { return }
        saved[id] = value
        defaults.set(try? JSONEncoder().encode(saved), forKey: "keyboards")
    }

    private static func systemReader() -> Reader {
        let client = IOHIDEventSystemClientCreateSimpleClient(nil)
        let key = "UserKeyMapping" as CFString
        return {
            guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return nil }
            var devices = [Device]()
            for service in services where IOHIDServiceClientConformsTo(service, 1, 6) != 0 {
                guard let id = IOHIDServiceClientGetRegistryID(service) as? UInt64 else { return nil }
                if IOHIDServiceClientCopyProperty(service, "VendorID" as CFString) as? Int == 1452,
                   IOHIDServiceClientCopyProperty(service, "ProductID" as CFString) as? Int == 34304 { continue }
                devices.append(Device(id: id, read: {
                    guard let raw = IOHIDServiceClientCopyProperty(service, key) else { return [] }
                    guard let value = raw as? Map else { throw Failure("Unknown keyboard mapping format.") }
                    return value
                }, write: { IOHIDServiceClientSetProperty(service, key, $0 as CFArray) }))
            }
            return devices
        }
    }

    private func withKeyboards<T>(_ body: ([Device]) throws -> T) throws -> T {
        // Keep the HID client alive for this scan only. A later connection can have a new registry ID.
        let read = makeReader()
        return try withExtendedLifetime(read) {
            guard let keyboards = read() else { throw Failure("Cannot read the keyboard list.") }
            return try body(keyboards)
        }
    }

    func inspect() throws -> Int {
        try withKeyboards { keyboards in
            for device in keyboards { _ = try device.read() }
            return keyboards.count
        }
    }

    func restore() throws {
        guard !saved.isEmpty else { return }
        do { try update(nil) }
        catch {
            // A transient HID failure during shutdown has no next timer tick.
            try update(nil)
        }
    }

    private(set) var hyperConflict = false

    func update(_ prefs: Preferences?) throws {
        try withKeyboards { try update($0, prefs: prefs) }
    }

    private func update(_ keyboards: [Device], prefs: Preferences?) throws {
        var failure: Error?
        var mappings: [(device: Device, current: Map, original: Map)] = []
        let connected = Set(keyboards.map(\.id))
        for id in saved.keys where !connected.contains(id) { remember(nil, for: id) }

        for device in keyboards {
            do {
                let current = try device.read()
                if let previous = saved[device.id], current != previous.applied {
                    remember(nil, for: device.id)
                }
                mappings.append((device, current, saved[device.id]?.original ?? current))
            } catch { failure = error }
        }

        // The event tap cannot tell which keyboard sent F18.
        let requested = prefs?.hyper == true
        hyperConflict = requested && mappings.contains { mapping in
            mapping.original.contains { entry in
                entry[src] == caps || entry[src] == f18 || entry[dst] == caps || entry[dst] == f18
            }
        }
        let applyHyper = requested && !hyperConflict && failure == nil
        for (device, current, original) in mappings {
            var target = original
            if applyHyper { target.append([src: caps, dst: f18]) }
            do {
                if target != current {
                    guard try device.read() == current else {
                        remember(nil, for: device.id)
                        if requested { hyperConflict = true }
                        continue
                    }
                    guard device.write(target) else {
                        let stillConnected = try withKeyboards { $0.contains { $0.id == device.id } }
                        if !stillConnected {
                            remember(nil, for: device.id)
                            continue
                        }
                        throw Failure("macOS denied keyboard mapping. Check Input Monitoring and Accessibility.")
                    }
                }
                remember(target == original ? nil : Snapshot(original: original, applied: target), for: device.id)
            } catch { failure = error }
        }
        if let failure { throw failure }
    }

    func toggleCaps() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { throw Failure("Keyboard service unavailable.") }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS
        else { throw Failure("Cannot access Caps Lock.") }
        defer { IOServiceClose(connection) }
        var enabled = false
        guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &enabled) == KERN_SUCCESS,
              IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), !enabled) == KERN_SUCCESS
        else { throw Failure("Cannot toggle Caps Lock.") }
    }
}

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
