import AppKit
import ApplicationServices
import Carbon

extension TemplateShortcut {
    private static let modifierKeys: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]
    private static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
                                       kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17,
                                       kVK_F18, kVK_F19, kVK_F20]
    private static let namedKeys: [Int: String] = [
        kVK_Space: "Пробел", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥",
        kVK_Escape: "Esc", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "Home", kVK_End: "End",
        kVK_PageUp: "PgUp", kVK_PageDown: "PgDn", kVK_Help: "Help"
    ]

    init(event: NSEvent) throws {
        guard event.type == .keyDown else { throw MessageTemplateError.invalidShortcut }
        let modifiers = Self.carbonModifiers(event.modifierFlags)
        let code = Int(event.keyCode)
        let typed = event.charactersIgnoringModifiers
        let key = Self.functionKeys.firstIndex(of: code).map { "F\($0 + 1)" } ?? Self.namedKeys[code] ??
            typed.flatMap { value in
                value.isEmpty || value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) ? nil : value.uppercased()
            } ?? "Клавиша \(code)"
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, label: Self.modifierLabel(modifiers) + key)
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        UInt32(modifierKeys.reduce(0) { $0 | (flags.contains($1.0) ? $1.1 : 0) })
    }

    static func modifierChord(_ modifiers: UInt32) -> Self {
        Self(keyCode: modifierKeyCode, modifiers: modifiers, label: modifierLabel(modifiers))
    }

    private static func modifierLabel(_ modifiers: UInt32) -> String {
        modifierKeys.filter { modifiers & UInt32($0.1) != 0 }.map(\.2).joined()
    }

    var supported: Bool {
        let required = UInt32(controlKey | optionKey | cmdKey)
        let supported = required | UInt32(shiftKey)
        let validKey = isModifierOnly ? modifiers.nonzeroBitCount >= 2 : keyCode <= UInt32(UInt16.max)
        return validKey && modifiers & ~supported == 0 && !label.isEmpty && label.count <= 32
    }

    var usesSearchKeystroke: Bool {
        modifiers & UInt32(controlKey | optionKey | cmdKey) == 0 &&
            !Self.functionKeys.contains(Int(keyCode)) &&
            ![kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape].contains(Int(keyCode))
    }

    var isStandardPaste: Bool { keyCode == UInt32(kVK_ANSI_V) && modifiers == UInt32(cmdKey) }
}

struct TemplateModifierGesture {
    private var previous: UInt32 = 0
    private var peak: UInt32 = 0
    private var releasing = false
    private var cancelled = false

    mutating func receive(_ type: NSEvent.EventType, modifiers: UInt32) -> UInt32? {
        guard type == .flagsChanged else {
            if modifiers != 0 || previous != 0 { cancelled = true }
            return nil
        }
        if modifiers == 0 {
            let result = !cancelled && peak.nonzeroBitCount >= 2 ? peak : nil
            self = Self()
            return result
        }
        let added = modifiers & ~previous
        let removed = previous & ~modifiers
        if added != 0 && (releasing || removed != 0) { cancelled = true }
        if removed != 0 { releasing = true }
        peak |= modifiers
        previous = modifiers
        return nil
    }
}

private let templateHotKeyHandler: EventHandlerUPP = { _, event, context in
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID), nil,
                                   MemoryLayout<EventHotKeyID>.size, nil, &id)
    guard status == noErr else { return status }
    return Unmanaged<TemplateGlobalHotKeys>.fromOpaque(context).takeUnretainedValue().handle(id, kind: GetEventKind(event))
}

final class TemplateGlobalHotKeys {
    private let signature: OSType = 0x4E535450
    private var nextID: UInt32 = 0
    private var handler: EventHandlerRef?
    private var identifiers: [UInt32: TemplateShortcut] = [:]
    private var modifierGesture = TemplateModifierGesture()
    var canObserveModifierShortcut: (() -> Bool)?
    var onRelease: ((TemplateShortcut) -> Void)?

    deinit { if let handler { RemoveEventHandler(handler) } }

    func register(_ shortcut: TemplateShortcut) throws -> () -> Void {
        guard shortcut.supported else { throw MessageTemplateError.invalidShortcut }
        if shortcut.isModifierOnly { return try monitorModifiers(shortcut) }
        guard !shortcut.isStandardPaste else { throw MessageTemplateError.shortcutUnavailable }
        guard let dispatcher = GetEventDispatcherTarget() else { throw MessageTemplateError.shortcutUnavailable }
        if handler == nil {
            let types = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
            ]
            let result = InstallEventHandler(dispatcher, templateHotKeyHandler, types.count, types,
                                             Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { throw MessageTemplateError.shortcutUnavailable }
        }
        nextID &+= 1
        let id = nextID
        var hotKey: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: signature, id: id),
                                         dispatcher, OptionBits(kEventHotKeyExclusive), &hotKey)
        guard result == noErr, let hotKey else { throw MessageTemplateError.shortcutUnavailable }
        identifiers[id] = shortcut
        return { [self] in
            UnregisterEventHotKey(hotKey)
            identifiers.removeValue(forKey: id)
        }
    }

    fileprivate func handle(_ identifier: EventHotKeyID, kind: UInt32) -> OSStatus {
        guard identifier.signature == signature, let shortcut = identifiers[identifier.id] else {
            return OSStatus(eventNotHandledErr)
        }
        if kind == UInt32(kEventHotKeyPressed) {
            _ = modifierGesture.receive(.keyDown, modifiers: shortcut.modifiers)
        } else if kind == UInt32(kEventHotKeyReleased) {
            onRelease?(shortcut)
        }
        return noErr
    }

    private func monitorModifiers(_ shortcut: TemplateShortcut) throws -> () -> Void {
        let events: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let observe: (NSEvent) -> Void = { [weak self] event in
            guard let self, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  canObserveModifierShortcut?() != false else {
                self?.modifierGesture = TemplateModifierGesture()
                return
            }
            if modifierGesture.receive(event.type, modifiers: TemplateShortcut.carbonModifiers(event.modifierFlags)) == shortcut.modifiers {
                onRelease?(shortcut)
            }
        }
        guard let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: observe) else {
            throw MessageTemplateError.shortcutUnavailable
        }
        guard let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { event in
            observe(event)
            return event
        }) else {
            NSEvent.removeMonitor(global)
            throw MessageTemplateError.shortcutUnavailable
        }
        return { [weak self] in
            NSEvent.removeMonitor(global)
            NSEvent.removeMonitor(local)
            self?.modifierGesture = TemplateModifierGesture()
        }
    }
}

struct TemplateFocus: Equatable {
    let pid: pid_t
    let window: AXUIElement
    let element: AXUIElement

    static func == (left: Self, right: Self) -> Bool {
        left.pid == right.pid && CFEqual(left.window, right.window) && CFEqual(left.element, right.element)
    }
}

final class TemplateClipboard {
    private enum Types {
        static let transaction = NSPasteboard.PasteboardType("local.robert.keepawake.template-paste")
        static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    }
    private struct Staged {
        let count: Int
        let id: String
        let previous: [NSPasteboardItem]
    }

    private let board: NSPasteboard
    private var staged: Staged?

    init(board: NSPasteboard) { self.board = board }

    func copy(_ text: String) throws {
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string) else { throw MessageTemplateError.copyFailed }
        board.clearContents()
        guard board.writeObjects([item]) else { throw MessageTemplateError.copyFailed }
    }

    func stage(_ text: String) throws {
        guard staged == nil else { throw MessageTemplateError.insertionUnavailable }
        if #available(macOS 15.4, *), board.accessBehavior == .alwaysDeny {
            throw MessageTemplateError.insertionUnavailable
        }
        let count = board.changeCount
        let previous = try snapshot()
        let id = UUID().uuidString
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string), item.setString(id, forType: Types.transaction),
              item.setString("", forType: Types.transient), board.changeCount == count else {
            throw MessageTemplateError.insertionUnavailable
        }
        let cleared = board.clearContents()
        guard board.writeObjects([item]) else {
            if board.changeCount == cleared, !previous.isEmpty { _ = board.writeObjects(previous) }
            throw MessageTemplateError.insertionUnavailable
        }
        let candidate = Staged(count: board.changeCount, id: id, previous: previous)
        guard owns(candidate) else { throw MessageTemplateError.insertionUnavailable }
        staged = candidate
    }

    var ownsStagedText: Bool { staged.map(owns) ?? false }

    func restore() {
        guard let staged else { return }
        self.staged = nil
        guard owns(staged) else { return }
        board.clearContents()
        if !staged.previous.isEmpty { _ = board.writeObjects(staged.previous) }
    }

    private func owns(_ candidate: Staged) -> Bool {
        board.changeCount == candidate.count &&
            board.pasteboardItems?.first?.string(forType: Types.transaction) == candidate.id &&
            board.changeCount == candidate.count
    }

    private func snapshot() throws -> [NSPasteboardItem] {
        var remaining = 8 * 1024 * 1024
        guard let items = board.pasteboardItems else {
            if board.types?.isEmpty == true { return [] }
            throw MessageTemplateError.insertionUnavailable
        }
        return try items.map { item in
            guard !item.types.contains(Types.concealed) else { throw MessageTemplateError.insertionUnavailable }
            let copy = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type), data.count <= remaining, copy.setData(data, forType: type) else {
                    throw MessageTemplateError.insertionUnavailable
                }
                remaining -= data.count
            }
            return copy
        }
    }
}

struct TemplatePasteKeystroke {
    let down: CGEvent
    let up: CGEvent

    init?() {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return nil }
        down.flags = .maskCommand
        up.flags = .maskCommand
        self.down = down
        self.up = up
    }

    func post(to pid: pid_t) {
        down.postToPid(pid)
        up.postToPid(pid)
    }
}

final class SystemTemplateInsertion {
    private static let terminalApps: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "dev.warp.Warp-Preview",
        "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper"
    ]
    private let clipboard = TemplateClipboard(board: .general)

    func authorized() -> Bool { AXIsProcessTrusted() }
    func postingAuthorized() -> Bool { CGPreflightPostEventAccess() }

    func requestAuthorization() {
        if authorized() && !postingAuthorized() {
            _ = CGRequestPostEventAccess()
        }
        if let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(page)
        }
    }

    func canWaitForFocus(of focus: TemplateFocus) -> Bool {
        guard let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        return frontmost == focus.pid || frontmost == getpid()
    }

    func capture() -> TemplateFocus? {
        guard authorized(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              app.bundleIdentifier.map({ !Self.terminalApps.contains($0) }) == true else { return nil }
        let process = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(process, 0.2)
        guard let window = element(attribute(process, kAXFocusedWindowAttribute)),
              let field = element(attribute(process, kAXFocusedUIElementAttribute)),
              let role = attribute(field, kAXRoleAttribute) as? String,
              [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              attribute(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              attribute(field, kAXEnabledAttribute) as? Bool != false,
              settable(field, kAXSelectedTextAttribute) || settable(field, kAXValueAttribute) ||
                settable(field, kAXSelectedTextRangeAttribute) else { return nil }
        return TemplateFocus(pid: app.processIdentifier, window: window, element: field)
    }

    func anchor(for focus: TemplateFocus) -> CGRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        guard let bounds = caretBounds(of: focus.element) ?? fieldBounds(of: focus.element) else { return nil }
        return CGRect(x: bounds.minX, y: primary.frame.maxY - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    private func caretBounds(of field: AXUIElement) -> CGRect? {
        guard let selection = axValue(attribute(field, kAXSelectedTextRangeAttribute)) else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selection, .cfRange, &range), range.location >= 0 else { return nil }
        range.length = 0
        guard let caret = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         caret, &result) == .success,
              let value = axValue(result) else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(value, .cgRect, &bounds), bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.width.isFinite, bounds.height.isFinite, bounds.height > 0 else { return nil }
        return bounds
    }

    private func fieldBounds(of field: AXUIElement) -> CGRect? {
        guard let position = axValue(attribute(field, kAXPositionAttribute)),
              let dimensions = axValue(attribute(field, kAXSizeAttribute)) else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(dimensions, .cgSize, &size),
              origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func axValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }

    func copy(_ text: String) throws { try clipboard.copy(text) }

    func paste(_ text: String, into focus: TemplateFocus) throws {
        guard capture() == focus else { throw MessageTemplateError.originalField }
        guard postingAuthorized() else { throw MessageTemplateError.pasteEventPermission }
        guard let keystroke = TemplatePasteKeystroke() else { throw MessageTemplateError.insertionUnavailable }
        do { try clipboard.stage(text) } catch { throw MessageTemplateError.clipboardUnavailable }
        guard capture() == focus else {
            clipboard.restore()
            throw MessageTemplateError.originalField
        }
        guard clipboard.ownsStagedText else {
            clipboard.restore()
            throw MessageTemplateError.clipboardUnavailable
        }
        keystroke.post(to: focus.pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(700)) { [clipboard] in clipboard.restore() }
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func settable(_ element: AXUIElement, _ name: String) -> Bool {
        var allowed = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &allowed) == .success && allowed.boolValue
    }
}
