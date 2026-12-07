import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

final class SettingsModel: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var hasAccess = false
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?

    @Published var isEnabled = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "enabled")
            refresh()
        }
    }

    @Published var playSound = UserDefaults.standard.bool(forKey: "playSound") {
        didSet {
            UserDefaults.standard.set(playSound, forKey: "playSound")
            monitor.playSound = playSound
        }
    }

    @Published var copyWithEditMenu = UserDefaults.standard.bool(forKey: "copyWithEditMenu") {
        didSet {
            UserDefaults.standard.set(copyWithEditMenu, forKey: "copyWithEditMenu")
            monitor.copyWithEditMenu = copyWithEditMenu
        }
    }

    private let monitor = ShortcutMonitor()

    init() {
        monitor.playSound = playSound
        monitor.copyWithEditMenu = copyWithEditMenu
    }

    func refresh() {
        let access = AXIsProcessTrusted()
        if hasAccess != access { hasAccess = access }

        let ready: Bool
        if isEnabled && access {
            ready = monitor.start()
        } else {
            monitor.stop()
            ready = false
        }
        if isReady != ready { isReady = ready }

        let currentLoginStatus = SMAppService.mainApp.status
        if loginStatus != currentLoginStatus { loginStatus = currentLoginStatus }
    }

    func requestAccess() {
        if !hasAccess {
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        } else if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        openPrivacySettings()
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
        refresh()
    }

    var statusTitle: String {
        if !hasAccess { return "Permission needed" }
        if !isEnabled { return "Paused" }
        return isReady ? "Shortcuts active" : "Keyboard access unavailable"
    }

    var statusSymbol: String {
        if !hasAccess || (isEnabled && !isReady) { return "exclamationmark.circle" }
        return isEnabled ? "checkmark.circle.fill" : "pause.circle"
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    private let accent = Color(nsColor: .systemTeal)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            if !model.hasAccess || (model.isEnabled && !model.isReady) {
                permissionCard
            }

            VStack(spacing: 10) {
                shortcutRow("Cut files or folders", keys: "⌘ X")
                Divider()
                shortcutRow("Move items into the open folder", keys: "⌘ V")
            }
            .padding(14)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Enable file cut and paste", isOn: $model.isEnabled)
                Toggle("Play a sound when cutting", isOn: $model.playSound)
                Toggle("Launch at login", isOn: Binding(
                    get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                    set: model.setLaunchAtLogin
                ))
                if model.loginStatus == .requiresApproval {
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error = model.loginError {
                    Text(error)
                        .foregroundStyle(.secondary)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)

            DisclosureGroup("Troubleshooting") {
                Toggle("Use the Edit menu to copy when cutting", isOn: $model.copyWithEditMenu)
                    .toggleStyle(.checkbox)
                    .padding(.top, 7)
                Text("Try this if Finder or ForkLift misses the cut shortcut.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            .font(.callout)
        }
        .padding(22)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Command X")
                    .font(.system(size: 21, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("File cut and paste for Finder and ForkLift")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(model.statusTitle, systemImage: model.statusSymbol)
                .font(.system(size: 13, weight: .semibold))
            Text("Allow Command X to change the cut and paste shortcuts while Finder or ForkLift is active.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open System Settings") { model.requestAccess() }
                .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    private func shortcutRow(_ label: String, keys: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
            Spacer()
            Text(keys)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                .accessibilityLabel(keys == "⌘ X" ? "Command X" : "Command V")
        }
        .accessibilityElement(children: .combine)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = SettingsModel()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var settingsWindow: NSWindow?
    private var refreshTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        let icon = NSImage(systemSymbolName: "command", accessibilityDescription: "Command X")
        icon?.isTemplate = true
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.image = icon
        updateStatus()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.updateStatus()
        }
        if !model.hasAccess {
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateStatus()
        menu.removeAllItems()

        let heading = NSMenuItem(title: model.statusTitle, action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        menu.addItem(.separator())

        if !model.hasAccess || (model.isEnabled && !model.isReady) {
            menu.addItem(item("Grant Keyboard Access…", action: #selector(showSettings)))
        }
        let title = model.isEnabled ? "Pause Shortcuts" : "Resume Shortcuts"
        menu.addItem(item(title, action: #selector(toggleEnabled)))
        menu.addItem(item("Settings…", action: #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit Command X", action: #selector(quit), key: "q"))
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = true
        return item
    }

    private func updateStatus() {
        model.refresh()
        statusItem.button?.toolTip = "Command X · \(model.statusTitle)"
        statusItem.button?.setAccessibilityLabel("Command X, \(model.statusTitle)")
    }

    @objc private func toggleEnabled() {
        model.isEnabled.toggle()
        updateStatus()
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(contentViewController: controller)
            window.title = "Command X Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("FolderShift Settings")
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

@main
enum FolderShiftApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
