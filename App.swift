import AppKit
import Carbon
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = Monitor()
    private var item: NSStatusItem?
    private var window: NSWindow?
    private var timer: Timer?
    private var signals = [DispatchSourceSignal]()
    var active = false
    var message = ""
    var hyperConflict: Bool { active && monitor.hyperConflict }
    var warning: String {
        guard hyperConflict else { return "" }
        return "Caps Lock or F18 is already mapped. Hyper and navigation are paused. Layout switching still works. Remove the conflicting mapping to resume automatically."
    }
    var layouts: [Layout] { monitor.layouts }
    lazy var login = SMAppService.mainApp.status
    private var config: Configuration?
    var prefs: Preferences {
        get { config?.settings ?? Preferences() }
        set {
            config?.settings = newValue
            save()
            monitor.preferences = newValue
            refresh()
        }
    }

    private func save() {
        do { try config?.write() }
        catch { message = error.localizedDescription; controls?.update() }
    }

    private func loadConfiguration() throws {
        do {
            config = try Configuration.read()
        } catch CocoaError.fileReadNoSuchFile {
            let defaults = UserDefaults.standard
            let previous = defaults.data(forKey: "settings")
                .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
            config = Configuration(enabled: defaults.bool(forKey: "enabled"),
                                   openAtLogin: login == .enabled || login == .requiresApproval,
                                   settings: previous ?? Preferences())
            try config?.write()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try loadConfiguration() }
        catch {
            message = "Cannot load ~/.config/keylet/settings.json. " + error.localizedDescription
            updateMenu()
            settings()
            return
        }
        monitor.failed = { [weak self] reason in self?.pause(reason) }
        monitor.preferences = prefs
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            signals.append(source)
            source.resume()
        }
        let notifications = DistributedNotificationCenter.default()
        notifications.addObserver(monitor, selector: #selector(Monitor.layoutChanged(_:)),
            name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
        notifications.addObserver(self, selector: #selector(sourcesChanged),
            name: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
            name: NSWorkspace.didWakeNotification, object: nil)
        if config?.enabled == true { start() }
        if let desired = config?.openAtLogin, desired != (login == .enabled || login == .requiresApproval) {
            do { try configureLogin(desired) }
            catch { message = error.localizedDescription; settings() }
        }
        updateMenu()
        if !active && !UserDefaults.standard.bool(forKey: "hasShownSettings") { settings() }
    }

    @objc func wake() {
        monitor.resetKeys()
        sourcesChanged()
    }

    @objc func sourcesChanged() {
        if active || window != nil { loadLayouts() }
        refresh()
    }

    func loadLayouts() {
        monitor.layouts = Layout.available()
        controls?.updateLayouts()
    }

    func refresh() {
        guard active else { return }
        let wasBlocked = hyperConflict
        do {
            try monitor.refresh()
            if wasBlocked != hyperConflict { updateMenu() }
        }
        catch { pause(error.localizedDescription) }
    }

    @objc func toggle() {
        guard config != nil else { settings(); return }
        if active {
            pause("")
            config?.enabled = false
            save()
        } else {
            start()
            if active {
                config?.enabled = true
                save()
            }
        }
    }

    private func start() {
        message = ""
        do {
            loadLayouts()
            try monitor.start()
            active = true
            timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
            timer?.tolerance = 1
            updateMenu()
        } catch { pause(error.localizedDescription) }
    }

    func pause(_ reason: String) {
        timer?.invalidate()
        timer = nil
        active = false
        message = reason
        do { try monitor.stop() }
        catch { message = error.localizedDescription }
        updateMenu()
        if !message.isEmpty { settings() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if active { try? monitor.stop() }
    }

    func updateMenu() {
        if item == nil { item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength) }
        let symbol = hyperConflict ? "exclamationmark.triangle" : (active ? "keyboard.fill" : "keyboard")
        item?.button?.image = NSImage(systemSymbolName: symbol,
                                     accessibilityDescription: "Keylet")
        item?.button?.image?.isTemplate = true
        item?.button?.toolTip = hyperConflict ? warning : (active ? "Keylet" : "Keylet paused")
        if item?.menu == nil {
            let menu = NSMenu()
            menu.addItem(withTitle: "", action: #selector(toggle), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Hyper paused — Caps Lock or F18 is mapped", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Keylet", action: #selector(quit), keyEquivalent: "q").target = self
            item?.menu = menu
        }
        item?.menu?.item(at: 1)?.isHidden = !hyperConflict
        item?.menu?.item(at: 0)?.title = active ? "Pause Keylet" : "Enable Keylet"
        controls?.update()
    }

    @objc func quit() { NSApp.terminate(nil) }

    private func configureLogin(_ enabled: Bool) throws {
        defer { login = SMAppService.mainApp.status }
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }

    func setLogin(_ enabled: Bool) {
        guard config != nil else { return }
        do {
            try configureLogin(enabled)
            message = ""
            config?.openAtLogin = enabled
            save()
        } catch { message = error.localizedDescription }
        controls?.update()
    }

    private var controls: SettingsView? { window?.contentView as? SettingsView }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        window = nil
    }

    @objc func settings() {
        if window == nil {
            loadLayouts()
            let view = SettingsView(app: self)
            let panel = NSWindow(contentRect: view.bounds, styleMask: [.titled, .closable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.title = "Keylet"
            panel.delegate = self
            panel.contentView = view
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        login = SMAppService.mainApp.status
        controls?.update()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        UserDefaults.standard.set(true, forKey: "hasShownSettings")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings()
        return true
    }
}
