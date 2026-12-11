import AppKit

protocol MessageTemplatePlatform: AnyObject {
    func authorized() -> Bool
    func postingAuthorized() -> Bool
    func requestAuthorization()
    func capture() -> TemplateFocus?
    func canWaitForFocus(of focus: TemplateFocus) -> Bool
    func anchor(for focus: TemplateFocus) -> CGRect?
    func paste(_ text: String, into focus: TemplateFocus) throws
    func copy(_ text: String) throws
}

extension SystemTemplateInsertion: MessageTemplatePlatform {}

extension MessageTemplatePlatform {
    var permissionIssue: MessageTemplateError? {
        if !authorized() { return .permission }
        if !postingAuthorized() { return .pasteEventPermission }
        return nil
    }
}

final class MessageTemplateController {
    private let store: MessageTemplateStore
    private let platform: MessageTemplatePlatform
    private let hotKeys = TemplateGlobalHotKeys()
    private let binding: TemplateShortcutBinding
    private(set) var catalog: MessageTemplateCatalog
    private let readError: Error?
    private var registrationError: Error?
    private var focus: TemplateFocus?
    private var inserting = false
    private var permissionPanel: TemplatePermissionPanel?
    private(set) lazy var picker = makePicker()
    private(set) lazy var settings = makeSettings()

    init(file: URL, platform: MessageTemplatePlatform = SystemTemplateInsertion(),
         register: TemplateShortcutBinding.Registration? = nil) {
        store = MessageTemplateStore(file: file)
        self.platform = platform
        let manager = hotKeys
        binding = TemplateShortcutBinding(register: register ?? manager.register)
        do {
            catalog = try store.load()
            readError = nil
        } catch {
            catalog = MessageTemplateCatalog()
            readError = error
        }
        hotKeys.onRelease = { [weak self] in self?.handleGlobalShortcut($0) }
        hotKeys.canObserveModifierShortcut = { [weak self] in self?.settings.isRecordingShortcut == false }
    }

    func start() {
        registrationError = nil
        let configured = catalog.globalShortcuts
        var active: [TemplateShortcutUse: TemplateShortcut] = [:]
        let uses: [TemplateShortcutUse] = [.openPanel] + catalog.templates.map { .insert($0.id) }
        for use in uses {
            guard let shortcut = configured[use] else { continue }
            var candidate = active
            candidate[use] = shortcut
            do {
                try binding.replaceAll(with: candidate) {}
                active = candidate
            } catch { registrationError = error }
        }
    }

    func handleGlobalShortcut(_ shortcut: TemplateShortcut) {
        if settings.isKeyWindow && settings.record(shortcut) { return }
        if binding.shortcut?.key == shortcut.key {
            if picker.isVisible {
                picker.orderOut(nil)
                focus = nil
            } else {
                showPicker()
            }
            return
        }
        if picker.isVisible && picker.useBinding(shortcut) { return }
        guard case .insert(let id) = binding.shortcuts.first(where: { $0.value.key == shortcut.key })?.key,
              let template = catalog.templates.first(where: { $0.id == id }), !inserting else { return }
        let original = picker.isVisible ? focus : platform.capture()
        insert(template, original: original, direct: !picker.isVisible)
    }

    func showPicker() {
        guard !inserting else { return }
        if picker.isVisible {
            picker.makeFirstResponder(picker.search)
            return
        }
        focus = platform.capture()
        picker.present(catalog, near: focus.flatMap(platform.anchor))
        if !catalog.templates.isEmpty && readError == nil && platform.permissionIssue == nil && focus != nil &&
            catalog.templates.contains(where: { $0.panelKey?.usesSearchKeystroke == true }) {
            picker.report("Tab — перейти в список для клавиш без модификаторов.")
        }
        if let readError { picker.report(readError.localizedDescription) }
        else if !catalog.templates.isEmpty, let issue = platform.permissionIssue { picker.report(issue.localizedDescription) }
        else if !catalog.templates.isEmpty && focus == nil { picker.report(MessageTemplateError.originalField.localizedDescription) }
    }

    func showSettings() {
        if picker.isVisible { picker.orderOut(nil) }
        settings.setShortcutLabel(catalog.panelShortcut, active: binding.shortcut != nil)
        if let error = readError ?? registrationError { settings.showError(error) }
        settings.refreshPermission()
        NSApplication.shared.activate(ignoringOtherApps: true)
        settings.makeKeyAndOrderFront(nil)
    }

    private func persist(_ next: MessageTemplateCatalog, retry: TemplateShortcutUse? = nil) throws {
        if let readError { throw readError }
        try next.validateShortcuts()
        let previous = catalog.globalShortcuts
        let globals = next.globalShortcuts.filter { use, shortcut in
            binding.shortcuts[use]?.key == shortcut.key || previous[use]?.key != shortcut.key || retry == use
        }
        try binding.replaceAll(with: globals) { try store.save(next) }
        catalog = next
        registrationError = binding.shortcuts.count == next.globalShortcuts.count ? nil : .some(MessageTemplateError.shortcutUnavailable)
    }

    private func save(_ entry: MessageTemplate) throws -> MessageTemplateCatalog {
        var next = catalog
        try next.save(entry)
        try persist(next, retry: .insert(entry.id))
        return catalog
    }

    private func delete(_ id: UUID) throws -> MessageTemplateCatalog {
        var next = catalog
        next.templates.removeAll { $0.id == id }
        try persist(next)
        return catalog
    }

    private func move(_ id: UUID, before destination: UUID?) throws -> MessageTemplateCatalog? {
        var next = catalog
        guard next.move(id, before: destination) else { return nil }
        try persist(next)
        return catalog
    }

    private func setShortcut(_ shortcut: TemplateShortcut?) throws {
        var next = catalog
        next.panelShortcut = shortcut
        try persist(next, retry: .openPanel)
        settings.setShortcutLabel(shortcut, active: binding.shortcut != nil)
    }

    private func makePicker() -> MessageTemplatePicker {
        let picker = MessageTemplatePicker()
        picker.onInsert = { [weak self, weak picker] in
            guard let self, picker?.isVisible == true else { return }
            insert($0, original: focus, direct: false)
        }
        picker.onCopy = { [weak self] in self?.copy($0) }
        picker.onSettings = { [weak self] in self?.showSettings() }
        return picker
    }

    private func makeSettings() -> MessageTemplateSettings {
        let window = MessageTemplateSettings(catalog: catalog)
        window.onSave = { [unowned self] in try save($0) }
        window.onDelete = { [unowned self] in try delete($0) }
        window.onMove = { [unowned self] in try move($0, before: $1) }
        window.onShortcut = { [unowned self] in try setShortcut($0) }
        window.onPermission = { [weak self] in
            guard let self else { return }
            let needsAccessibility = !platform.authorized()
            platform.requestAuthorization()
            if needsAccessibility {
                if permissionPanel == nil { permissionPanel = TemplatePermissionPanel() }
                permissionPanel?.present(near: settings)
            }
        }
        window.permissionIssue = { [platform] in platform.permissionIssue }
        window.onAccessibilityGranted = { [weak self] in self?.permissionPanel?.orderOut(nil) }
        return window
    }

    private func refuse(_ error: Error, template: MessageTemplate, direct: Bool) {
        if direct {
            focus = nil
            picker.present(catalog, near: nil, selecting: template.id)
        } else if !picker.isVisible {
            picker.makeKeyAndOrderFront(nil)
            picker.makeFirstResponder(picker.search)
        }
        picker.report(error.localizedDescription)
    }

    private func insert(_ template: MessageTemplate, original: TemplateFocus?, direct: Bool) {
        guard !inserting else { return }
        let issue = platform.permissionIssue
        guard issue == nil, let original else {
            refuse(issue ?? MessageTemplateError.originalField, template: template, direct: direct)
            return
        }
        inserting = true
        if !direct { picker.orderOut(nil) }
        // Let AppKit return keyboard focus to the external field before rechecking it.
        DispatchQueue.main.async { [weak self] in self?.finishInsert(template, original: original, direct: direct, retries: 3) }
    }

    private func finishInsert(_ template: MessageTemplate, original: TemplateFocus, direct: Bool, retries: Int) {
        let current = platform.capture()
        if current == nil, retries > 0, platform.permissionIssue == nil, platform.canWaitForFocus(of: original) {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45)) { [weak self] in
                self?.finishInsert(template, original: original, direct: direct, retries: retries - 1)
            }
            return
        }
        defer { inserting = false }
        let gate = TemplatePasteGate(authorized: platform.authorized, currentTarget: { current }, performPaste: platform.paste)
        do {
            if let issue = platform.permissionIssue { throw issue }
            try gate.insert(template.text, into: original)
            focus = nil
        } catch {
            refuse(error, template: template, direct: direct)
        }
    }

    private func copy(_ template: MessageTemplate) {
        guard picker.isVisible, !inserting else { return }
        do {
            try platform.copy(template.text)
            picker.orderOut(nil)
            focus = nil
        } catch { picker.report(error.localizedDescription) }
    }
}
