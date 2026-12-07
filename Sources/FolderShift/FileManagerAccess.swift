import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum FileManagerAccess {
    private static let supportedApps: Set<String> = [
        "com.apple.finder",
        "com.binarynights.forklift",
        "com.binarynights.forklift-setapp",
        "com.binarynights.forklift-3"
    ]

    static func supports(_ application: NSRunningApplication) -> Bool {
        application.bundleIdentifier.map { supportedApps.contains($0.lowercased()) } ?? false
    }

    static func isEditingText(in pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let focus = attribute(app, kAXFocusedUIElementAttribute as String),
              CFGetTypeID(focus) == AXUIElementGetTypeID() else {
            return false
        }

        let element = unsafeDowncast(focus, to: AXUIElement.self)
        let role = attribute(element, kAXRoleAttribute as String) as? String
        let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"]
        return role.map { textRoles.contains($0) } ?? false
    }

    /// Locate the standard Copy command by its shortcut, including in localized menus.
    static func copyWithEditMenu(in pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let menuBar = attribute(app, kAXMenuBarAttribute as String),
              CFGetTypeID(menuBar) == AXUIElementGetTypeID() else {
            return false
        }

        let topLevel = children(of: unsafeDowncast(menuBar, to: AXUIElement.self))
        for menuItem in topLevel {
            for menu in children(of: menuItem) {
                guard let copy = children(of: menu).first(where: isCopyMenuItem) else { continue }
                return AXUIElementPerformAction(copy, kAXPressAction as CFString) == .success
            }
        }

        return false
    }

    private static func isCopyMenuItem(_ item: AXUIElement) -> Bool {
        let character = attribute(item, kAXMenuItemCmdCharAttribute as String) as? String
        guard character?.lowercased() == "c" else { return false }
        let modifiers = attribute(item, kAXMenuItemCmdModifiersAttribute as String) as? Int
        let enabled = attribute(item, kAXEnabledAttribute as String) as? Bool
        return modifiers == 0 && enabled == true
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute as String) as? [AXUIElement] ?? []
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }
}

enum ShortcutKey {
    static func letter(in event: CGEvent, keyCode: CGKeyCode) -> String? {
        let character = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased()
        if let character, character.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return character
        }

        switch Int(keyCode) {
        case kVK_ANSI_X: return "x"
        case kVK_ANSI_C: return "c"
        case kVK_ANSI_V: return "v"
        default: return nil
        }
    }

    static func copyKeyCode() -> CGKeyCode {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return CGKeyCode(kVK_ANSI_C)
        }

        let data = Unmanaged<CFData>.fromOpaque(rawLayout).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return CGKeyCode(kVK_ANSI_C) }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)

        for keyCode in 0..<128 {
            var deadKey: UInt32 = 0
            var length = 0
            var output: [UniChar] = [0, 0, 0, 0]
            let status = UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8),
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKey, output.count, &length, &output
            )
            if status == noErr, length == 1, output[0] == 99 || output[0] == 67 {
                return CGKeyCode(keyCode)
            }
        }
        return CGKeyCode(kVK_ANSI_C)
    }
}
