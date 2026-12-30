import Carbon
import CoreGraphics

struct Stroke: Equatable {
    let code: Int
    let flags: CGEventFlags
    let action: Keyboard.Action

    init(_ code: Int, _ flags: CGEventFlags = [], _ action: Keyboard.Action = .pass) {
        self.code = code
        self.flags = flags
        self.action = action
    }
}

var keys = Keyboard()
var settings = Preferences()
@discardableResult
func send(_ code: Int, _ type: CGEventType, _ flags: CGEventFlags = [], at ms: UInt64 = 0) -> Stroke {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: type == .keyDown)!
    event.type = type
    event.timestamp = ms * 1_000_000
    event.flags = flags
    let action = keys.process(event, settings)
    return Stroke(Int(event.getIntegerValueField(.keyboardEventKeycode)), event.flags, action)
}

func expect<T: Equatable>(_ result: T, _ expected: T, line: Int = #line) {
    if result != expected {
        print("Line \(line): expected \(expected), got \(result)")
        exit(1)
    }
}

// #given
settings.left = "A"
settings.right = "B"
// #when
send(kVK_Command, .flagsChanged, .maskCommand)
let left = send(kVK_Command, .flagsChanged, at: 299)
send(kVK_RightCommand, .flagsChanged, .maskCommand)
let right = send(kVK_RightCommand, .flagsChanged, at: 100)
send(kVK_Command, .flagsChanged, .maskCommand)
let long = send(kVK_Command, .flagsChanged, at: 301)
// #then
expect([left.action, right.action, long.action], [.select("A"), .select("B"), .pass])

// #given
send(kVK_Command, .flagsChanged, .maskCommand)
// #when
let copy = send(kVK_ANSI_C, .keyDown, .maskCommand)
let release = send(kVK_Command, .flagsChanged, at: 50)
// #then
expect([copy, release], [Stroke(kVK_ANSI_C, .maskCommand), Stroke(kVK_Command)])

// #given
settings.space = "A"
send(kVK_RightCommand, .flagsChanged, .maskCommand)
// #when
let search = send(kVK_Space, .keyDown, .maskCommand)
let end = send(kVK_RightCommand, .flagsChanged, at: 80)
// #then
expect([search, end], [Stroke(kVK_Space, .maskCommand, .select("A")), Stroke(kVK_RightCommand)])

// #given
let shift: CGEventFlags = [.maskShift, CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))]
// #when
send(kVK_RightShift, .flagsChanged, shift)
send(kVK_RightShift, .flagsChanged, at: 30)
let second = send(kVK_RightShift, .flagsChanged, shift, at: 140)
// #then
expect(second.action, .toggleCaps)

// #given
let arrowFlags: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]
send(kVK_F18, .keyDown)
send(kVK_ANSI_D, .keyDown)
send(kVK_ANSI_F, .keyDown)
// #when
let selection = send(kVK_ANSI_H, .keyDown)
send(kVK_F18, .keyUp)
let up = send(kVK_ANSI_H, .keyUp)
// #then
expect([selection, up], Array(repeating: Stroke(kVK_LeftArrow, [arrowFlags, .maskShift, .maskAlternate]), count: 2))

// #given
keys = Keyboard()
send(kVK_F18, .keyDown)
// #when
let window = send(kVK_LeftArrow, .keyDown, arrowFlags)
let bottom = send(kVK_ANSI_O, .keyDown)
// #then
expect([window, bottom], [Stroke(kVK_LeftArrow, [arrowFlags, .maskControl, .maskCommand, .maskShift]),
                          Stroke(kVK_DownArrow, [arrowFlags, .maskCommand])])
// #given
keys = Keyboard()
let leftKey: CGEventFlags = [.maskCommand, CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))]
let rightKey: CGEventFlags = [.maskCommand, CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))]
// #when
send(kVK_Command, .flagsChanged, leftKey)
send(kVK_RightCommand, .flagsChanged, [leftKey, rightKey], at: 20)
let firstRelease = send(kVK_Command, .flagsChanged, rightKey, at: 40)
let lastRelease = send(kVK_RightCommand, .flagsChanged, at: 60)
// #then
expect([firstRelease.action, lastRelease.action], [.pass, .pass])

// #given
keys = Keyboard()
send(kVK_F18, .keyDown)
send(kVK_ANSI_H, .keyDown)
send(kVK_ANSI_D, .keyDown)
send(kVK_F18, .keyUp)
// #when
let freshH = send(kVK_ANSI_H, .keyDown)
let freshD = send(kVK_ANSI_D, .keyDown)
// #then
expect([freshH, freshD], [Stroke(kVK_ANSI_H), Stroke(kVK_ANSI_D)])

// #given
keys = Keyboard()
send(kVK_F18, .keyDown)
// #when
settings.hyper = false
let plainA = send(kVK_ANSI_A, .keyDown)
// #then
expect(plainA, Stroke(kVK_ANSI_A))

func checkRestoration() throws {
    // #given
    let suite = "KeyletTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let original: Devices.Map = [["HIDKeyboardModifierMappingSrc": 0x700000004,
                                  "HIDKeyboardModifierMappingDst": 0x700000005],
                                 ["HIDKeyboardModifierMappingSrc": 0x700000035,
                                  "HIDKeyboardModifierMappingDst": 0x700000064],
                                 ["HIDKeyboardModifierMappingSrc": 0x700000064,
                                  "HIDKeyboardModifierMappingDst": 0x700000035]]
    var current = original
    let device = Devices.Device(id: 1, read: { current }, write: { current = $0; return true })
    var available = true
    let devices = Devices(defaults: defaults) { { available ? [device] : nil } }
    try devices.update(Preferences())
    expect(current, original + [["HIDKeyboardModifierMappingSrc": 0x700000039,
                                 "HIDKeyboardModifierMappingDst": 0x70000006d]])
    // #when
    available = false
    do {
        try devices.update(Preferences())
        fatalError("A failed keyboard scan must not look like a successful update")
    } catch is Failure {}
    let restarted = Devices(defaults: defaults) {
        return {
            defer { available = true }
            return available ? [device] : nil
        }
    }
    try restarted.restore()
    // #then
    expect(current, original)
}
try checkRestoration()
print("Keyboard scenarios passed")

func checkConfiguration() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("settings.json")
    var config = Configuration(enabled: true, openAtLogin: false, settings: Preferences())
    config.settings.left = "com.apple.keylayout.US"
    config.settings.tap = 400
    config.settings.doubleTap = 225
    config.settings.navigation = false
    try config.write(to: file)
    var legacy = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    var options = legacy["settings"] as! [String: Any]
    precondition(options["swap"] == nil)
    options["swap"] = true
    legacy["settings"] = options
    try JSONSerialization.data(withJSONObject: legacy).write(to: file)
    let restored = try Configuration.read(from: file)
    precondition(restored.enabled && !restored.openAtLogin)
    precondition(restored.settings.left == "com.apple.keylayout.US")
    precondition(restored.settings.tap == 400 && restored.settings.doubleTap == 225)
    precondition(!restored.settings.navigation)
    config.enabled = false
    config.openAtLogin = true
    try config.write(to: file)
    let changed = try Configuration.read(from: file)
    precondition(!changed.enabled && changed.openAtLogin)
    config.settings.tap = -1
    try config.write(to: file)
    do {
        _ = try Configuration.read(from: file)
        fatalError("Negative intervals would trap during conversion to UInt64")
    } catch is Failure {}
}
try checkConfiguration()

func checkHyperConflicts() throws {
    let suite = "KeyletConflictTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let src = "HIDKeyboardModifierMappingSrc"
    let dst = "HIDKeyboardModifierMappingDst"
    let caps: UInt64 = 0x700000039
    let f18: UInt64 = 0x70000006d
    let hyper = [src: caps, dst: f18]
    let other: Devices.Map = [[src: 4, dst: 5]]
    var current = other
    var second: Devices.Map = []
    var writes = 0
    let first = Devices.Device(id: 1, read: { current }, write: { current = $0; writes += 1; return true })
    let extra = Devices.Device(id: 2, read: { second }, write: { second = $0; return true })
    func makeMonitor() -> Monitor {
        let monitor = Monitor(devices: Devices(defaults: defaults) { { [first, extra] } })
        monitor.preferences.left = "English"
        monitor.preferences.right = "Cyrillic"
        return monitor
    }
    var monitor = makeMonitor()
    @discardableResult
    func stroke(_ code: Int, _ type: CGEventType, _ flags: CGEventFlags = []) -> Stroke {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: type == .keyDown)!
        event.type = type
        event.flags = flags
        let action = monitor.process(event)
        return Stroke(Int(event.getIntegerValueField(.keyboardEventKeycode)), event.flags, action)
    }
    for mapping in [hyper, [src: caps, dst: 6], [src: 7, dst: f18], [src: f18, dst: 8]] {
        current = other + [mapping]
        try monitor.refreshMappings()
        expect(monitor.hyperConflict, true)
        expect(current, other + [mapping])
        expect(writes, 0)
        expect(second, [])
        expect(stroke(kVK_F18, .keyDown), Stroke(kVK_F18))
        expect(stroke(kVK_ANSI_H, .keyDown), Stroke(kVK_ANSI_H))
        stroke(kVK_F18, .keyUp)
        for (code, layout) in [(kVK_Command, "English"), (kVK_RightCommand, "Cyrillic")] {
            stroke(code, .flagsChanged, .maskCommand)
            expect(stroke(code, .flagsChanged), Stroke(code, [], .select(layout)))
        }
    }

    current = other
    try monitor.refreshMappings()
    expect(monitor.hyperConflict, false)
    expect(current, other + [hyper])
    expect(second, [hyper])
    monitor = makeMonitor()
    try monitor.refreshMappings()
    expect(monitor.hyperConflict, false)
    expect(writes, 1)
    expect(stroke(kVK_F18, .keyDown), Stroke(kVK_F18, [], .consume))
    expect(stroke(kVK_ANSI_A, .keyDown), Stroke(kVK_ANSI_A, [.maskCommand, .maskShift, .maskControl]))

    let leftArrow = Stroke(kVK_LeftArrow, [.maskNumericPad, .maskSecondaryFn])
    expect(stroke(kVK_ANSI_H, .keyDown), leftArrow)
    let foreign = other + [[src: caps, dst: 9]]
    current = foreign
    try monitor.refreshMappings()
    expect(monitor.hyperConflict, true)
    expect(writes, 1)
    expect(second, [])
    expect(stroke(kVK_ANSI_H, .keyUp), leftArrow)
    expect(stroke(kVK_ANSI_H, .keyDown), Stroke(kVK_ANSI_H))
    stroke(kVK_Command, .flagsChanged, .maskCommand)
    current = other
    try monitor.refreshMappings()
    expect(stroke(kVK_Command, .flagsChanged), Stroke(kVK_Command, [], .select("English")))
    expect(stroke(kVK_F18, .keyDown), Stroke(kVK_F18, [], .consume))
    expect(stroke(kVK_ANSI_H, .keyDown), leftArrow)
    current = foreign
    try monitor.stop()
    expect(current, foreign)
    monitor.preferences.hyper = false
    current = other
    try monitor.refreshMappings()
    expect(current, other)
    monitor.preferences.hyper = true
    try monitor.refreshMappings()
    expect(current, other + [hyper])
    try monitor.stop()
    expect(current, other)
    expect(second, [])
}
try checkHyperConflicts()
print("Hyper conflict scenarios passed")

func checkSearchLayout() {
    let monitor = Monitor()
    monitor.preferences.space = "English"
    monitor.preferences.right = "Cyrillic"
    var layout = "Cyrillic"
    var time = 10.0
    var selections = [String]()
    monitor.currentLayout = { layout }
    monitor.now = { time }
    monitor.selectLayout = { id, _ in selections.append(id); layout = id; return true }
    func key(_ code: Int, _ type: CGEventType, _ flags: CGEventFlags = []) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: type == .keyDown)!
        event.type = type
        event.flags = flags
        expect(monitor.handle(event), false)
    }
    let change = Notification(name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))
    func summon() {
        layout = "Cyrillic"
        key(kVK_Command, .flagsChanged, .maskCommand)
        key(kVK_Space, .keyDown, .maskCommand)
        key(kVK_Space, .keyUp, .maskCommand)
        key(kVK_Command, .flagsChanged)
        monitor.layoutChanged(change)
        expect(layout, "English")
    }
    summon()
    expect(selections, ["English"])
    time += 0.08
    layout = "Cyrillic"
    monitor.layoutChanged(change)
    expect(layout, "English")
    layout = "Cyrillic"
    monitor.layoutChanged(change)
    expect(selections, ["English", "English"])

    summon()
    key(kVK_RightCommand, .flagsChanged, .maskCommand)
    key(kVK_RightCommand, .flagsChanged)
    monitor.layoutChanged(change)
    expect(layout, "Cyrillic")

    summon()
    time += 1
    layout = "Cyrillic"
    monitor.layoutChanged(change)
    expect(layout, "Cyrillic")

    summon()
    layout = "Other"
    monitor.layoutChanged(change)
    expect(layout, "Other")

    summon()
    key(kVK_ANSI_F, .keyDown)
    layout = "Cyrillic"
    monitor.layoutChanged(change)
    expect(layout, "Cyrillic")

    summon()
    monitor.resetKeys()
    layout = "Cyrillic"
    monitor.layoutChanged(change)
    expect(layout, "Cyrillic")
}
checkSearchLayout()
print("Command-Space recovery scenarios passed")

func checkKeyboardReconnect() throws {
    let suite = "KeyletReconnect." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let src = "HIDKeyboardModifierMappingSrc"
    let dst = "HIDKeyboardModifierMappingDst"
    let hyper: Devices.Map = [[src: 0x700000039, dst: 0x70000006d]]
    let original: Devices.Map = [[src: 0x700000004, dst: 0x700000005]]
    var builtIn: Devices.Map = []
    var external = original
    let laptop = Devices.Device(id: 1, read: { builtIn }, write: { builtIn = $0; return true })
    func bluetooth(_ id: UInt64) -> Devices.Device {
        Devices.Device(id: id, read: { external }, write: { external = $0; return true })
    }
    var connected = [laptop]
    let devices = Devices(defaults: defaults) {
        let snapshot = connected
        return { snapshot }
    }
    try devices.update(Preferences())
    expect(builtIn, hyper)
    connected.append(bluetooth(2))
    try devices.update(Preferences())
    expect(external, original + hyper)
    expect(builtIn, hyper)

    connected = [laptop]
    try devices.update(Preferences())
    external = original
    connected.append(bluetooth(3))
    try devices.update(Preferences())
    expect(external, original + hyper)
    expect(builtIn, hyper)

    connected = [laptop, bluetooth(4)]
    try devices.update(Preferences())
    expect(devices.hyperConflict, true)
    expect(external, original + hyper)
    expect(builtIn, [])
    external = original
    try devices.update(Preferences())
    expect(devices.hyperConflict, false)
    expect(external, original + hyper)
    expect(builtIn, hyper)
    try devices.restore()
    expect(external, original)
    expect(builtIn, [])
}
try checkKeyboardReconnect()
print("Keyboard reconnect scenarios passed")

func checkDisconnectDuringWrite() throws {
    let suite = "KeyletDisconnect." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var builtIn: Devices.Map = []
    let laptop = Devices.Device(id: 1, read: { builtIn }, write: { builtIn = $0; return true })
    var connected = [laptop]
    let devices = Devices(defaults: defaults) {
        let snapshot = connected
        return { snapshot }
    }
    connected.append(Devices.Device(id: 2, read: { [] }, write: { _ in
        connected = [laptop]
        return false
    }))
    do { try devices.update(Preferences()) }
    catch { print("Disconnect interrupted Hyper:", error.localizedDescription); exit(1) }
    expect(builtIn, [["HIDKeyboardModifierMappingSrc": 0x700000039,
                      "HIDKeyboardModifierMappingDst": 0x70000006d]])
    connected.append(Devices.Device(id: 3, read: { [] }, write: { _ in false }))
    do {
        try devices.update(Preferences())
        fatalError("A failed write to a connected keyboard must still be reported")
    } catch is Failure {}
    try devices.restore()
    expect(builtIn, [])
}
try checkDisconnectDuringWrite()
print("Disconnect during write scenarios passed")
