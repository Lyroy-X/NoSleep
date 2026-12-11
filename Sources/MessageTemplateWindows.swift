import AppKit
import Carbon

private func templateStack(_ views: [NSView], axis: NSUserInterfaceLayoutOrientation = .vertical) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = axis
    stack.alignment = axis == .vertical ? .leading : .centerY
    stack.spacing = 8
    if axis == .vertical {
        for view in views { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }
    return stack
}

private func mountTemplates(_ stack: NSStackView, in window: NSWindow) {
    guard let view = window.contentView else { return }
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
        stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
        stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14)
    ])
}

private func templateList(_ table: NSTableView, label: String) -> NSScrollView {
    table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Template")))
    table.headerView = nil
    table.rowHeight = 28
    table.style = .plain
    table.setAccessibilityLabel(label)
    let scroll = NSScrollView()
    scroll.documentView = table
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .bezelBorder
    return scroll
}

private func templateRow(_ template: MessageTemplate, showCommand: Bool) -> NSView {
    let title = NSTextField(labelWithString: template.title)
    title.lineBreakMode = .byTruncatingTail
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let slot = NSTextField(labelWithString: template.panelKey?.label ?? "")
    if !showCommand, let key = template.panelKey { slot.setAccessibilityLabel("Клавиша в панели \(key.label)") }
    slot.textColor = .secondaryLabelColor
    slot.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = NSView()
    let stack = templateStack([title, NSView(), slot], axis: .horizontal)
    stack.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 7),
        stack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -7),
        stack.centerYAnchor.constraint(equalTo: row.centerYAnchor)
    ])
    return row
}

private func templateInfo(_ text: String = "") -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.textColor = .secondaryLabelColor
    return label
}

private final class TemplatePickerRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.23).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 2), xRadius: 5, yRadius: 5).fill()
    }
}

final class MessageTemplatePicker: NSPanel, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    let search = NSSearchField()
    let table = NSTableView()
    let preview: NSTextView
    let feedback = templateInfo()
    private(set) var results: [MessageTemplate] = []
    private var catalog = MessageTemplateCatalog()
    var onInsert: ((MessageTemplate) -> Void)?
    var onCopy: ((MessageTemplate) -> Void)?
    var onSettings: (() -> Void)?
    private(set) lazy var insertButton = NSButton(title: "Вставить", target: self, action: #selector(insertSelection))
    private lazy var copyButton = NSButton(title: "Скопировать", target: self, action: #selector(copySelection))
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        let previewScroll = NSTextView.scrollableTextView()
        preview = previewScroll.documentView as! NSTextView
        super.init(contentRect: NSRect(x: 0, y: 0, width: 455, height: 389),
                   styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Шаблоны"
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        delegate = self
        search.placeholderString = "Поиск по названию и тексту"
        search.setAccessibilityLabel("Поиск шаблонов")
        search.sendsSearchStringImmediately = true
        search.delegate = self
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClick)
        let list = templateList(table, label: "Шаблоны сообщений")
        list.heightAnchor.constraint(equalToConstant: 174).isActive = true
        preview.isEditable = false
        preview.isSelectable = true
        preview.isRichText = false
        preview.drawsBackground = false
        preview.font = .systemFont(ofSize: NSFont.systemFontSize)
        preview.textColor = .secondaryLabelColor
        preview.textContainer?.lineBreakMode = .byWordWrapping
        preview.textContainer?.widthTracksTextView = true
        preview.textContainerInset = NSSize(width: 0, height: 4)
        preview.setAccessibilityLabel("Текст выбранного шаблона")
        previewScroll.drawsBackground = false
        previewScroll.hasHorizontalScroller = false
        previewScroll.autohidesScrollers = true
        previewScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 68).isActive = true
        feedback.setAccessibilityLabel("Состояние вставки")
        feedback.heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        copyButton.toolTip = "⌘↩ — скопировать текст"
        insertButton.toolTip = "↩ — вставить в исходное поле"
        defaultButtonCell = insertButton.cell as? NSButtonCell
        let settings = NSButton(title: "Настроить…", target: self, action: #selector(openSettings))
        let spacer = NSView()
        let actions = templateStack([settings, spacer, copyButton, insertButton], axis: .horizontal)
        mountTemplates(templateStack([search, list, previewScroll, feedback, actions]), in: self)
    }

    func present(_ catalog: MessageTemplateCatalog, near target: CGRect?, selecting id: UUID? = nil) {
        self.catalog = catalog
        search.stringValue = ""
        feedback.stringValue = ""
        refresh(selecting: id)
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let targetScreen = target.flatMap { bounds in
            screens.first { $0.frame.contains(CGPoint(x: bounds.midX, y: bounds.midY)) }
        }
        let anchor = targetScreen == nil ? CGRect(origin: pointer, size: .zero) : target ?? .zero
        if let screen = targetScreen ?? screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
            setFrameOrigin(Self.position(size: frame.size, near: anchor, within: screen.visibleFrame))
        } else { center() }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(search)
    }

    static func position(size: CGSize, near anchor: CGRect, within area: CGRect) -> CGPoint {
        let gap: CGFloat = 10
        let below = anchor.minY - gap - size.height
        let above = anchor.maxY + gap
        let right = anchor.maxX + gap
        let left = anchor.minX - gap - size.width
        var origin = CGPoint(x: anchor.minX, y: below)
        if below < area.minY {
            if above + size.height <= area.maxY {
                origin.y = above
            } else if right + size.width <= area.maxX || left >= area.minX {
                origin = CGPoint(x: right + size.width <= area.maxX ? right : left, y: anchor.maxY - size.height)
            } else if area.maxY - anchor.maxY > anchor.minY - area.minY {
                origin.y = above
            }
        }
        return CGPoint(x: max(area.minX, min(origin.x, area.maxX - size.width)),
                       y: max(area.minY, min(origin.y, area.maxY - size.height)))
    }

    func report(_ message: String) {
        feedback.stringValue = message
        NSAccessibility.post(element: feedback, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func windowDidResignKey(_ notification: Notification) { if isVisible { orderOut(nil) } }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    func controlTextDidChange(_ notification: Notification) { refresh() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch command {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.insertTab(_:)): makeFirstResponder(table)
        case #selector(NSResponder.insertNewline(_:)): insertSelection()
        case #selector(NSResponder.cancelOperation(_:)): orderOut(nil)
        default: return false
        }
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleShortcut(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if !handleShortcut(event) { super.sendEvent(event) }
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if let shortcut = try? TemplateShortcut(event: event), useBinding(shortcut, repeats: event.isARepeat) { return true }
        return handleReturn(event)
    }

    @discardableResult
    func useBinding(_ shortcut: TemplateShortcut, repeats: Bool = false) -> Bool {
        if (firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        if shortcut.usesSearchKeystroke,
           let editor = search.currentEditor(), firstResponder === editor { return false }
        guard let entry = catalog.templates.first(where: { $0.panelKey?.key == shortcut.key }) else { return false }
        if !repeats { choose(entry) }
        return true
    }

    private func handleReturn(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter),
              (firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard modifiers.isEmpty || modifiers == .command else { return false }
        if !event.isARepeat {
            if modifiers == .command { copySelection() }
            else { insertSelection() }
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { TemplatePickerRow() }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        templateRow(results[row], showCommand: true)
    }
    func tableViewSelectionDidChange(_ notification: Notification) { updatePreview() }

    @objc func insertSelection() {
        if results.indices.contains(table.selectedRow) { onInsert?(results[table.selectedRow]) }
    }
    @objc func copySelection() {
        if results.indices.contains(table.selectedRow) { onCopy?(results[table.selectedRow]) }
    }
    private func choose(_ template: MessageTemplate) {
        // Keep a refused favorite available for explicit copy, even after filtering.
        search.stringValue = ""
        refresh(selecting: template.id)
        onInsert?(template)
    }

    @objc private func openSettings() { orderOut(nil); onSettings?() }
    @objc private func doubleClick() { if table.clickedRow >= 0 { insertSelection() } }

    private func refresh(selecting id: UUID? = nil) {
        let previous = id ?? (results.indices.contains(table.selectedRow) ? results[table.selectedRow].id : nil)
        results = catalog.matching(search.stringValue)
        table.reloadData()
        if !results.isEmpty {
            let index = results.firstIndex(where: { $0.id == previous }) ?? 0
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
        updatePreview()
    }

    private func moveSelection(by step: Int) {
        guard !results.isEmpty else { return }
        let next = min(max(table.selectedRow + step, 0), results.count - 1)
        table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    private func updatePreview() {
        let selected = results.indices.contains(table.selectedRow) ? results[table.selectedRow] : nil
        let text = selected?.text ?? (catalog.templates.isEmpty ? "Добавьте первый шаблон в настройках." : "Шаблоны не найдены.")
        if preview.string != text {
            preview.string = text
            preview.scrollToBeginningOfDocument(nil)
        }
        insertButton.isEnabled = selected != nil
        copyButton.isEnabled = selected != nil
    }
}

final class MessageTemplateSettings: NSWindow, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private enum ShortcutField: Int, CaseIterable {
        case panel, direct, picker
        var title: String {
            switch self {
            case .panel: return "Открыть панель"
            case .direct: return "Вставить без панели"
            case .picker: return "Выбрать внутри панели"
            }
        }
    }

    let table = NSTableView()
    let nameField = NSTextField()
    let textEditor: NSTextView
    let feedback = templateInfo()
    private let permission = templateInfo()
    private lazy var permissionButtons = templateStack([
        NSButton(title: "Показать NoSleep в Finder", target: self, action: #selector(revealApplication)),
        NSButton(title: "Разрешения macOS…", target: self, action: #selector(requestPermission))
    ], axis: .horizontal)
    private var recorders: [ShortcutField: NSButton] = [:]
    private var keyLabels: [ShortcutField: NSTextField] = [:]
    private var pickerKey: TemplateShortcut?
    private var directKey: TemplateShortcut?
    private var panelKey: TemplateShortcut?
    private var panelKeyActive = false
    private var accessibilityMissing = false
    private var recording: ShortcutField?
    private var modifierRecording = TemplateModifierGesture()
    var isRecordingShortcut: Bool { recording != nil }
    private var templates: [MessageTemplate] = []
    private var original = MessageTemplate()
    private static let templateIDType = NSPasteboard.PasteboardType("app.nosleep.template-id")
    private(set) lazy var moveUpButton = NSButton(title: "Выше", target: self, action: #selector(moveSelectedTemplateUp))
    private(set) lazy var moveDownButton = NSButton(title: "Ниже", target: self, action: #selector(moveSelectedTemplateDown))
    private lazy var deleteButton = NSButton(title: "Удалить…", target: self, action: #selector(deleteTemplate))
    var onSave: ((MessageTemplate) throws -> MessageTemplateCatalog)?
    var onDelete: ((UUID) throws -> MessageTemplateCatalog)?
    var onMove: ((UUID, UUID?) throws -> MessageTemplateCatalog?)?
    var onShortcut: ((TemplateShortcut?) throws -> Void)?
    var onPermission: (() -> Void)?
    var onAccessibilityGranted: (() -> Void)?
    var permissionIssue: (() -> MessageTemplateError?)?

    init(catalog: MessageTemplateCatalog) {
        let editorScroll = NSTextView.scrollableTextView()
        textEditor = editorScroll.documentView as! NSTextView
        super.init(contentRect: NSRect(x: 0, y: 0, width: 734, height: 488),
                   styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        title = "Настройки шаблонов"
        isReleasedWhenClosed = false
        delegate = self
        setFrameAutosaveName("NoSleep.MessageTemplates")
        if frame.width < 724 { setContentSize(NSSize(width: 734, height: 488)) }
        table.dataSource = self
        table.delegate = self
        let list = templateList(table, label: "Библиотека шаблонов")
        table.registerForDraggedTypes([Self.templateIDType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        table.toolTip = "Перетащите шаблон, чтобы изменить порядок в панели вставки."
        list.widthAnchor.constraint(greaterThanOrEqualToConstant: 188).isActive = true
        list.heightAnchor.constraint(equalToConstant: 260).isActive = true
        let add = NSButton(title: "Новый шаблон", target: self, action: #selector(addTemplate))
        moveUpButton.setAccessibilityLabel("Переместить шаблон выше")
        moveDownButton.setAccessibilityLabel("Переместить шаблон ниже")
        let orderButtons = templateStack([moveUpButton, moveDownButton], axis: .horizontal)
        orderButtons.distribution = .fillEqually
        let left = templateStack([list, orderButtons, add])

        nameField.placeholderString = "Например, Ревью изменений"
        nameField.setAccessibilityLabel("Название шаблона")
        nameField.usesSingleLineMode = true
        textEditor.isRichText = false
        textEditor.isAutomaticQuoteSubstitutionEnabled = false
        textEditor.isAutomaticDashSubstitutionEnabled = false
        textEditor.isAutomaticTextReplacementEnabled = false
        textEditor.isAutomaticSpellingCorrectionEnabled = false
        textEditor.setAccessibilityLabel("Текст шаблона")
        editorScroll.borderType = .bezelBorder
        editorScroll.hasVerticalScroller = true
        editorScroll.heightAnchor.constraint(equalToConstant: 124).isActive = true
        let revert = NSButton(title: "Сбросить правки", target: self, action: #selector(revertTemplate))
        let save = NSButton(title: "Сохранить", target: self, action: #selector(saveTemplate))
        let actions = templateStack([deleteButton, NSView(), revert, save], axis: .horizontal)
        let right = templateStack([nameField, editorScroll, shortcutRow(.direct), shortcutRow(.picker), actions])
        right.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let editor = NSStackView(views: [left, right])
        editor.orientation = .horizontal
        editor.alignment = .top
        editor.spacing = 12

        permission.toolTip = Bundle.main.bundleURL.path
        let permissionRow = templateStack([permission, NSView(), permissionButtons], axis: .horizontal)
        feedback.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        mountTemplates(templateStack([shortcutRow(.panel), editor, permissionRow, feedback]), in: self)
        refresh(catalog, selecting: catalog.matching("").first?.id)
    }

    func setShortcutLabel(_ shortcut: TemplateShortcut?, active: Bool) {
        panelKey = shortcut
        panelKeyActive = active
        refreshShortcutLabels()
    }

    func showError(_ error: Error) { feedback.stringValue = error.localizedDescription }
    func windowDidBecomeKey(_ notification: Notification) { refreshPermission() }
    func windowDidResignKey(_ notification: Notification) {
        guard recording != nil else { return }
        stopRecording()
        feedback.stringValue = "Запись отменена. Нажмите «Записать…», чтобы повторить."
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        recordEvent(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if !recordEvent(event) { super.sendEvent(event) }
    }

    func refreshPermission() {
        let issue = permissionIssue?()
        permissionButtons.isHidden = issue == nil
        accessibilityMissing = false
        switch issue {
        case .permission:
            accessibilityMissing = true
            permission.stringValue = "У этой копии нет «Универсального доступа»"
        case .pasteEventPermission:
            permission.stringValue = "macOS блокирует команду вставки"
            onAccessibilityGranted?()
        case .none:
            permission.stringValue = "Автовставка разрешена"
            onAccessibilityGranted?()
        default: permission.stringValue = "Доступно ручное копирование"
        }
        refreshShortcutLabels()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { templates.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        templateRow(templates[row], showCommand: false)
    }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if original.id == templates[row].id || !dirty { return true }
        feedback.stringValue = "Сохраните или сбросьте текущие правки."
        return false
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
        if templates.indices.contains(table.selectedRow) { edit(templates[table.selectedRow]) }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard templates.indices.contains(row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(templates[row].id.uuidString, forType: Self.templateIDType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        var insertion = row
        if operation == .on, templates.indices.contains(row) {
            let point = tableView.convert(info.draggingLocation, from: nil)
            if point.y > tableView.rect(ofRow: row).midY { insertion += 1 }
        }
        guard draggedTemplate(info, insertingAt: insertion) != nil else { return [] }
        tableView.setDropRow(insertion, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard dropOperation == .above, let id = draggedTemplate(info, insertingAt: row) else { return false }
        return moveTemplate(id, to: row)
    }

    private func draggedTemplate(_ info: NSDraggingInfo, insertingAt row: Int) -> UUID? {
        guard info.draggingSource as? NSTableView === table, (0...templates.count).contains(row),
              let value = info.draggingPasteboard.string(forType: Self.templateIDType),
              let id = UUID(uuidString: value), let source = templates.firstIndex(where: { $0.id == id }),
              row != source, row != source + 1 else { return nil }
        return id
    }

    @objc private func moveSelectedTemplateUp() {
        let row = table.selectedRow
        guard row > 0, templates.indices.contains(row) else { return }
        moveTemplate(templates[row].id, to: row - 1)
    }

    @objc private func moveSelectedTemplateDown() {
        let row = table.selectedRow
        guard templates.indices.contains(row), row + 1 < templates.count else { return }
        moveTemplate(templates[row].id, to: row + 2)
    }

    @discardableResult
    private func moveTemplate(_ id: UUID, to row: Int) -> Bool {
        endEditing(for: nil)
        guard !dirty else {
            feedback.stringValue = "Сохраните или сбросьте текущие правки."
            return false
        }
        let destination = templates.indices.contains(row) ? templates[row].id : nil
        do {
            guard let updated = try onMove?(id, destination) else { return false }
            refresh(updated, selecting: id)
            table.scrollRowToVisible(table.selectedRow)
            feedback.stringValue = "Порядок шаблонов сохранён."
            return true
        } catch {
            showError(error)
            return false
        }
    }

    @objc func saveTemplate() {
        endEditing(for: nil)
        let entry = draft
        do {
            guard let updated = try onSave?(entry) else { return }
            refresh(updated, selecting: entry.id)
            feedback.stringValue = "Шаблон сохранён."
        } catch { showError(error) }
    }

    @objc func addTemplate() {
        endEditing(for: nil)
        guard !dirty else { feedback.stringValue = "Сохраните или сбросьте текущие правки."; return }
        table.deselectAll(nil)
        edit(MessageTemplate())
        makeFirstResponder(nameField)
    }

    @objc private func deleteTemplate() {
        guard templates.contains(where: { $0.id == original.id }) else { return }
        let id = original.id
        let alert = NSAlert()
        alert.messageText = "Удалить шаблон «\(original.title)»?"
        alert.addButton(withTitle: "Отмена")
        alert.addButton(withTitle: "Удалить")
        alert.beginSheetModal(for: self) { [weak self] result in
            guard result == .alertSecondButtonReturn, let self else { return }
            do {
                if let catalog = try self.onDelete?(id) {
                    self.refresh(catalog, selecting: catalog.matching("").first?.id)
                    self.feedback.stringValue = "Шаблон удалён."
                }
            } catch { self.showError(error) }
        }
    }

    @objc private func revertTemplate() { edit(original); feedback.stringValue = "" }
    @objc private func requestPermission() { onPermission?() }
    @objc private func revealApplication() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }

    private func shortcutRow(_ field: ShortcutField) -> NSView {
        let label = templateInfo("Не назначена")
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let record = NSButton(title: "Записать…", target: self, action: #selector(recordShortcut))
        record.tag = field.rawValue
        record.setAccessibilityLabel("Записать клавишу: \(field.title)")
        let clear = NSButton(title: "Сбросить", target: self, action: #selector(clearShortcut))
        clear.tag = field.rawValue
        clear.setAccessibilityLabel("Сбросить клавишу: \(field.title)")
        recorders[field] = record
        keyLabels[field] = label
        return templateStack([NSTextField(labelWithString: field.title), label, NSView(), record, clear], axis: .horizontal)
    }

    @objc private func recordShortcut(_ sender: NSButton) {
        guard let field = ShortcutField(rawValue: sender.tag) else { return }
        if recording == field { stopRecording(); feedback.stringValue = ""; return }
        endEditing(for: nil)
        recording = field
        refreshShortcutLabels()
        feedback.stringValue = field == .panel ? "Нажмите и отпустите клавишу или сочетание, например ⌘⌥." :
            "Нажмите клавишу или сочетание."
    }

    @objc private func clearShortcut(_ sender: NSButton) {
        guard let field = ShortcutField(rawValue: sender.tag) else { return }
        do {
            try updateShortcut(nil, field: field)
            stopRecording()
            feedback.stringValue = field == .panel ? "Хоткей панели сброшен." : "Нажмите «Сохранить», чтобы применить."
        } catch { showError(error) }
    }

    private func recordEvent(_ event: NSEvent) -> Bool {
        guard let recording else { return false }
        if recording == .panel && (event.type == .flagsChanged || event.type == .keyDown) {
            let modifiers = TemplateShortcut.carbonModifiers(event.modifierFlags)
            if let chord = modifierRecording.receive(event.type, modifiers: modifiers) {
                _ = record(TemplateShortcut.modifierChord(chord))
            }
            if event.type == .flagsChanged { return true }
        }
        guard event.type == .keyDown else { return false }
        if !event.isARepeat, let shortcut = try? TemplateShortcut(event: event) { _ = record(shortcut) }
        return true
    }

    @discardableResult
    func record(_ shortcut: TemplateShortcut) -> Bool {
        guard let field = recording else { return false }
        if shortcut.isModifierOnly && field != .panel { return true }
        do {
            try updateShortcut(shortcut, field: field)
            stopRecording()
            feedback.stringValue = field == .panel ? "Хоткей открытия панели сохранён." : "Нажмите «Сохранить», чтобы применить клавишу."
            if field != .picker && shortcut.modifiers == 0 {
                feedback.stringValue += " Одиночная глобальная клавиша перехватывается во всех приложениях."
            }
        } catch { showError(error) }
        return true
    }

    private func updateShortcut(_ shortcut: TemplateShortcut?, field: ShortcutField) throws {
        switch field {
        case .panel: try onShortcut?(shortcut)
        case .direct: directKey = shortcut
        case .picker: pickerKey = shortcut
        }
    }

    private func stopRecording() {
        recording = nil
        modifierRecording = TemplateModifierGesture()
        refreshShortcutLabels()
    }

    private func refreshShortcutLabels() {
        let keys: [ShortcutField: TemplateShortcut?] = [.panel: panelKey, .direct: directKey, .picker: pickerKey]
        for field in ShortcutField.allCases {
            let key = keys[field] ?? nil
            let unavailable = field == .panel && key != nil &&
                (!panelKeyActive || (key?.isModifierOnly == true && accessibilityMissing))
            keyLabels[field]?.stringValue = key.map { $0.label + (unavailable ? " · Недоступна" : "") } ?? "Не назначена"
            recorders[field]?.title = recording == field ? "Отмена" : (key == nil ? "Записать…" : "Изменить…")
        }
    }

    private var draft: MessageTemplate {
        let legacy = pickerKey == original.panelKey ? original.slot : nil
        return MessageTemplate(id: original.id, title: nameField.stringValue, text: textEditor.string,
                               slot: legacy, pickerShortcut: legacy == nil ? pickerKey : original.pickerShortcut,
                               directShortcut: directKey)
    }
    private var dirty: Bool { draft != original }

    private func edit(_ template: MessageTemplate) {
        original = template
        nameField.stringValue = template.title
        textEditor.string = template.text
        directKey = template.directShortcut
        pickerKey = template.panelKey
        stopRecording()
        let row = templates.firstIndex(where: { $0.id == template.id })
        deleteButton.isEnabled = row != nil
        moveUpButton.isEnabled = row.map { $0 > 0 } ?? false
        moveDownButton.isEnabled = row.map { $0 + 1 < templates.count } ?? false
    }

    private func refresh(_ catalog: MessageTemplateCatalog, selecting id: UUID?) {
        templates = catalog.matching("")
        table.reloadData()
        if let index = templates.firstIndex(where: { $0.id == id }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            edit(templates[index])
        } else {
            table.deselectAll(nil)
            edit(MessageTemplate())
        }
    }
}

final class TemplatePermissionIcon: NSImageView, NSDraggingSource {
    let application: URL

    init(application: URL) {
        self.application = application
        super.init(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
        let bundleIcon = NSWorkspace.shared.icon(forFile: application.path)
        // Materialize the workspace icon at twice the view size for the panel and drag preview.
        bundleIcon.size = NSSize(width: 128, height: 128)
        image = bundleIcon.tiffRepresentation.flatMap { NSImage(data: $0) } ?? bundleIcon
        imageScaling = .scaleProportionallyDown
        setAccessibilityLabel("NoSleep — перетащить в системные настройки")
    }

    required init?(coder: NSCoder) { nil }

    func pasteboardWriter() -> NSPasteboardWriting { application as NSURL }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let image else { return }
        let item = NSDraggingItem(pasteboardWriter: pasteboardWriter())
        item.setDraggingFrame(bounds, contents: image)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

final class TemplatePermissionPanel: NSPanel {
    let icon: TemplatePermissionIcon

    init(application: URL = Bundle.main.bundleURL) {
        icon = TemplatePermissionIcon(application: application)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 448, height: 110),
                   styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Универсальный доступ для NoSleep"
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let guide = templateInfo("Перетащите иконку NoSleep в список приложений в «Универсальном доступе».")
        guide.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        mountTemplates(templateStack([icon, guide], axis: .horizontal), in: self)
    }

    func present(near settings: NSWindow) {
        if let area = (settings.screen ?? NSScreen.main)?.visibleFrame {
            setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.minY + 40))
        }
        orderFrontRegardless()
    }
}
