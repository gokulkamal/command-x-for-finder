import AppKit
import ApplicationServices
import AudioToolbox
import Carbon.HIToolbox

final class ShortcutMonitor {
    private enum KeyRewrite {
        case copy(code: CGKeyCode)
        case move
        case swallow
    }

    private struct DeferredPaste {
        let pid: pid_t
        let keyCode: CGKeyCode
    }

    private static let ownEvent: Int64 = 0x465348494654
    private static let modifiers: CGEventFlags = [
        .maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn
    ]
    private static let fileTypes: Set<NSPasteboard.PasteboardType> = [
        .fileURL, .init("NSFilenamesPboardType"), .init("com.apple.finder.pboard-file-list")
    ]

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var cut = CutSession()
    private var clipboardTimer: Timer?
    private var deferredPaste: DeferredPaste?
    private var rewrites: [CGKeyCode: KeyRewrite] = [:]
    private var sound: SystemSoundID = 0

    var playSound = false
    var copyWithEditMenu = false

    init() {
        let url = URL(fileURLWithPath: "/System/Library/Sounds/Tink.aiff")
        if AudioServicesCreateSystemSoundID(url as CFURL, &sound) == kAudioServicesNoError {
            var isUISound: UInt32 = 1
            _ = AudioServicesSetProperty(
                kAudioServicesPropertyIsUISound, UInt32(MemoryLayout<SystemSoundID>.size), &sound,
                UInt32(MemoryLayout<UInt32>.size), &isUISound
            )
        }
    }

    deinit {
        stop()
        if sound != 0 {
            AudioServicesDisposeSystemSoundID(sound)
        }
    }

    func start() -> Bool {
        if let tap, CGEvent.tapIsEnabled(tap: tap) { return true }
        stop()
        let events = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: events,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                return Unmanaged<ShortcutMonitor>.fromOpaque(context)
                    .takeUnretainedValue().handle(type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            return false
        }

        self.tap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    func stop() {
        cancelCut()
        rewrites.removeAll()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
    }

    private func handle(_ type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancelCut()
            rewrites.removeAll()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return nil
        }

        let unchanged = Unmanaged.passUnretained(event)
        guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent else {
            return unchanged
        }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp {
            guard let rewrite = rewrites.removeValue(forKey: keyCode) else { return unchanged }
            return apply(rewrite, to: event)
        }
        guard type == .keyDown else { return unchanged }

        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return rewrites[keyCode] == nil ? unchanged : nil
        }
        rewrites.removeValue(forKey: keyCode)
        let flags = event.flags.intersection(Self.modifiers)
        if keyCode == kVK_Escape, flags.isEmpty {
            if activeFileManager(for: event) != nil { cancelCut() }
            return unchanged
        }
        guard flags == .maskCommand || flags == [.maskCommand, .maskAlternate],
              let letter = ShortcutKey.letter(in: event, keyCode: keyCode) else {
            return unchanged
        }

        if (flags == .maskCommand && letter == "c") || (flags.contains(.maskAlternate) && letter == "v") {
            cancelCut()
            return unchanged
        }
        guard flags == .maskCommand, letter == "x" || letter == "v" else { return unchanged }
        guard letter == "x" || cut.isTracking else { return unchanged }
        guard let app = activeFileManager(for: event) else {
            if letter == "x" { cancelCut() }
            return unchanged
        }

        let pid = app.processIdentifier
        if FileManagerAccess.isEditingText(in: pid) {
            if letter == "x" { cancelCut() }
            return unchanged
        }

        if letter == "x" {
            cancelCut()
            cut.begin(revision: NSPasteboard.general.changeCount, now: ProcessInfo.processInfo.systemUptime)
            startObservingClipboard()
            if copyWithEditMenu {
                // Menu traversal runs after the event tap callback, outside its timeout.
                DispatchQueue.main.async { [weak self, weak request = clipboardTimer] in
                    guard let self, let request, self.clipboardTimer === request,
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                    guard FileManagerAccess.copyWithEditMenu(in: pid) else {
                        self.postShortcut(code: ShortcutKey.copyKeyCode(), flags: .maskCommand, to: pid)
                        return
                    }
                }
                return replace(.swallow, keyCode: keyCode, event: event)
            }
            return replace(.copy(code: ShortcutKey.copyKeyCode()), keyCode: keyCode, event: event)
        }

        refreshClipboard()
        switch cut.paste(revision: NSPasteboard.general.changeCount) {
        case .passThrough:
            return unchanged
        case .waitForCopy:
            deferredPaste = DeferredPaste(pid: pid, keyCode: keyCode)
            return replace(.swallow, keyCode: keyCode, event: event)
        case .move:
            return replace(.move, keyCode: keyCode, event: event)
        }
    }

    private func activeFileManager(for event: CGEvent) -> NSRunningApplication? {
        guard let front = NSWorkspace.shared.frontmostApplication, FileManagerAccess.supports(front) else {
            return nil
        }
        let target = event.getIntegerValueField(.eventTargetUnixProcessID)
        return target <= 0 || target == Int64(front.processIdentifier) ? front : nil
    }

    private func replace(_ rewrite: KeyRewrite, keyCode: CGKeyCode, event: CGEvent) -> Unmanaged<CGEvent>? {
        rewrites[keyCode] = rewrite
        return apply(rewrite, to: event)
    }

    private func apply(_ rewrite: KeyRewrite, to event: CGEvent) -> Unmanaged<CGEvent>? {
        switch rewrite {
        case let .copy(code):
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(code))
            event.keyboardSetUnicodeString(stringLength: 0, unicodeString: nil)
        case .move:
            event.flags.insert(.maskAlternate)
            event.keyboardSetUnicodeString(stringLength: 0, unicodeString: nil)
        case .swallow:
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func startObservingClipboard() {
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            self?.refreshClipboard()
        }
        clipboardTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func refreshClipboard() {
        let board = NSPasteboard.general
        let revision = board.changeCount
        let update = cut.observe(
            revision: revision, now: ProcessInfo.processInfo.systemUptime,
            containsFiles: board.availableType(from: Array(Self.fileTypes)) != nil && board.changeCount == revision
        )
        guard update != .waiting else { return }

        clipboardTimer?.invalidate()
        clipboardTimer = nil
        let request = deferredPaste
        deferredPaste = nil
        guard update == .captured else { return }

        if playSound, sound != 0 { AudioServicesPlaySystemSound(sound) }
        guard let request,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == request.pid,
              !FileManagerAccess.isEditingText(in: request.pid),
              cut.paste(revision: board.changeCount) == .move else { return }

        postShortcut(code: request.keyCode, flags: [.maskCommand, .maskAlternate], to: request.pid)
    }

    private func cancelCut() {
        cut.cancel()
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        deferredPaste = nil
    }

    private func postShortcut(code: CGKeyCode, flags: CGEventFlags, to pid: pid_t) {
        let source = CGEventSource(stateID: .privateState)
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: keyDown) else { return }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: Self.ownEvent)
            event.postToPid(pid)
        }
    }
}
