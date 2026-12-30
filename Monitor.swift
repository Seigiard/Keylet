import AppKit
import Carbon
import os.signpost

final class Monitor {
    private var port: CFMachPort?
    private var keyboard = Keyboard()
    private let devices: Devices
    var hyperConflict: Bool { devices.hyperConflict }

    init(devices: Devices = Devices()) { self.devices = devices }

    private var recovery: (previous: String, target: String, deadline: TimeInterval)?
    var currentLayout: () -> String = { Layout.current }
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var selectLayout: (String, [Layout]) -> Bool = { id, layouts in
        guard let target = layouts.first(where: { $0.id == id }) else { return false }
        return TISSelectInputSource(target.source) == noErr
    }

    private let timing = OSLog(subsystem: "dev.seigiard.Keylet", category: .pointsOfInterest)
    var preferences = Preferences() {
        didSet {
            recovery = nil
            if oldValue.hyper != preferences.hyper || oldValue.navigation != preferences.navigation {
                resetKeys()
            }
        }
    }

    var layouts: [Layout] = []
    var failed: (String) -> Void = { _ in }

    func resetKeys() {
        keyboard = Keyboard()
        recovery = nil
    }

    func start() throws {
        guard port == nil else { return }
        guard AXIsProcessTrusted() else {
            throw Failure("Allow Keylet in Accessibility, then try again.")
        }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                let monitor = Unmanaged<Monitor>.fromOpaque(context!).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    monitor.resetKeys()
                    if let port = monitor.port { CGEvent.tapEnable(tap: port, enable: true) }
                } else if monitor.handle(event) { return nil }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
                throw Failure("Cannot monitor keys. Check Accessibility and Input Monitoring, then reopen Keylet.")
            }
        port = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        try refresh()
    }

    func refresh() throws {
        guard port != nil else { return }
        try refreshMappings()
    }

    func refreshMappings() throws {
        try devices.update(preferences)
        if hyperConflict { keyboard.releaseHyper() }
    }

    func process(_ event: CGEvent) -> Keyboard.Action {
        var effective = preferences
        if hyperConflict { effective.hyper = false }
        return keyboard.process(event, effective)
    }

    func stop() throws {
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        port = nil
        resetKeys()
        try devices.restore()
    }

    @objc func layoutChanged(_ notification: Notification) {
        guard let request = recovery else { return }
        guard now() < request.deadline else { recovery = nil; return }
        let current = currentLayout()
        if current == request.target { return }
        recovery = nil
        if current == request.previous { _ = selectLayout(request.target, layouts) }
    }

    func handle(_ event: CGEvent) -> Bool {
        if recovery != nil {
            switch event.type {
            case .keyUp: break
            case .flagsChanged where !event.flags.contains(.maskCommand) &&
                [kVK_Command, kVK_RightCommand].contains(Int(event.getIntegerValueField(.keyboardEventKeycode))):
                break
            default: recovery = nil
            }
        }
        do {
            switch process(event) {
            case .consume: return true
            case .pass: break
            case .select(let id):
                let span = OSSignpostID(log: timing)
                os_signpost(.begin, log: timing, name: "Select layout", signpostID: span)
                defer { os_signpost(.end, log: timing, name: "Select layout", signpostID: span) }
                let fromSpace = event.type == .keyDown && event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Space)
                let previous = fromSpace ? currentLayout() : nil
                guard selectLayout(id, layouts) else {
                    throw Failure("Layout unavailable. Choose another keyboard layout.")
                }
                if let previous, !previous.isEmpty, previous != id {
                    recovery = (previous, id, now() + 0.25)
                }
            case .toggleCaps:
                try devices.toggleCaps()
            }
        } catch {
            DispatchQueue.main.async { self.failed(error.localizedDescription) }
        }
        return false
    }
}
