import AppKit
import ApplicationServices
import Carbon

private func templateCheck(_ condition: Bool, _ message: String) {
    guard condition else {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

private func checkTemplateRefusal(_ error: MessageTemplateError, _ operation: () throws -> Void) {
    do {
        try operation()
        templateCheck(false, "expected \(error)")
    } catch let actual as MessageTemplateError {
        templateCheck(actual == error, "unexpected refusal \(actual) for \(error)")
    } catch {
        templateCheck(false, "unexpected test error \(error)")
    }
}

private final class TemplateTestPlatform: MessageTemplatePlatform {
    var allowed = true
    var postingAllowed = true
    var temporaryFocusLosses = 0
    var waitingAllowed = true
    var focus: TemplateFocus?
    var anchorBounds: CGRect?
    var copies: [String] = []
    let destination = NSTextView()
    var pastes = 0
    func authorized() -> Bool { allowed }
    func postingAuthorized() -> Bool { postingAllowed }
    func requestAuthorization() { templateCheck(false, "fixture requested host permission") }
    func capture() -> TemplateFocus? {
        guard temporaryFocusLosses > 0 else { return focus }
        temporaryFocusLosses -= 1
        return nil
    }
    func canWaitForFocus(of focus: TemplateFocus) -> Bool { waitingAllowed }
    func anchor(for focus: TemplateFocus) -> CGRect? { anchorBounds }
    func paste(_ text: String, into focus: TemplateFocus) throws {
        pastes += 1
        destination.insertText(text, replacementRange: destination.selectedRange())
    }
    func copy(_ text: String) throws { copies.append(text) }
}

private func templateKey(_ characters: String, _ key: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                     context: nil, characters: characters, charactersIgnoringModifiers: characters,
                     isARepeat: false, keyCode: key)!
}

private func templateFlags(_ flags: NSEvent.ModifierFlags, key: Int) -> NSEvent {
    NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                     context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(key))!
}

private func templateModifierGestureTests() {
    let command = UInt32(cmdKey)
    let chord = UInt32(cmdKey | optionKey)
    var gesture = TemplateModifierGesture()
    func flags(_ values: UInt32...) -> [UInt32] {
        values.compactMap { gesture.receive(.flagsChanged, modifiers: $0) }
    }
    templateCheck(flags(command, chord, command).isEmpty, "modifier chord fired before release")
    templateCheck(flags(0, 0) == [chord], "modifier chord did not fire exactly once")
    templateCheck(flags(command, 0).isEmpty, "a single modifier fired the panel")
    _ = flags(command, chord)
    _ = gesture.receive(.keyDown, modifiers: chord)
    templateCheck(flags(command, 0).isEmpty, "typing with the modifier chord toggled the panel")
    _ = flags(command, chord)
    _ = gesture.receive(.leftMouseDown, modifiers: chord)
    templateCheck(flags(command, 0).isEmpty, "clicking with the modifier chord toggled the panel")
    templateCheck(flags(command, chord, command, chord, 0).isEmpty, "changing a chord during release toggled the panel")
    templateCheck(flags(UInt32(optionKey), chord, UInt32(optionKey), 0) == [chord], "reversing modifier order failed after cancellation")
}

private func templatePickerPositionTests() {
    let display = CGRect(x: -1200, y: 120, width: 1200, height: 800)
    let panel = CGSize(width: 455, height: 400)
    let normal = CGRect(x: -900, y: 600, width: 200, height: 25)
    let below = MessageTemplatePicker.position(size: panel, near: normal, within: display)
    templateCheck(below == CGPoint(x: -900, y: 190), "picker was not placed immediately below the field")
    let edge = CGRect(x: -170, y: 140, width: 100, height: 20)
    let above = MessageTemplatePicker.position(size: panel, near: edge, within: display)
    templateCheck(above == CGPoint(x: -455, y: 170), "picker was not clamped above the field near the display edge")
    let tall = CGRect(x: -1000, y: 330, width: 200, height: 340)
    let beside = MessageTemplatePicker.position(size: panel, near: tall, within: display)
    templateCheck(beside == CGPoint(x: -790, y: 270), "picker covered a tall field when there was room beside it")
}

func messageTemplateHotKeyProbe(_ action: String) throws {
    NSApplication.shared.setActivationPolicy(.accessory)
    let registry = TemplateGlobalHotKeys()
    if action == "--modifiers" {
        let shortcut = TemplateShortcut.modifierChord(UInt32(cmdKey | optionKey))
        let remove = try registry.register(shortcut)
        remove()
        let removeAfterRetry = try registry.register(shortcut)
        removeAfterRetry()
        return
    }
    let chord = TemplateShortcut(keyCode: UInt32(kVK_ANSI_G), modifiers: UInt32(cmdKey | controlKey | shiftKey | optionKey),
                                 label: "⌃⌥⇧⌘G")
    if action == "--collide" {
        checkTemplateRefusal(.shortcutUnavailable) {
            let unregister = try registry.register(chord)
            unregister()
        }
        return
    }
    let unregister = try registry.register(chord)
    defer { unregister() }
    if action == "--hold" {
        print("REGISTERED")
        fflush(stdout)
        _ = readLine()
    }
    if action == "--dispatch" {
        var releases: [TemplateShortcut] = []
        registry.onRelease = { releases.append($0) }
        func send(_ kind: Int, signature: OSType = 0x4E535450) -> OSStatus {
            var event: EventRef?
            let created = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), GetCurrentEventTime(),
                                      EventAttributes(kEventAttributeNone), &event)
            templateCheck(created == noErr && event != nil, "could not create fixture keyboard event")
            guard let event else { return created }
            defer { ReleaseEvent(event) }
            var identifier = EventHotKeyID(signature: signature, id: 1)
            let set = SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        MemoryLayout<EventHotKeyID>.size, &identifier)
            templateCheck(set == noErr, "could not attach fixture hotkey identifier")
            return SendEventToEventTarget(event, GetEventDispatcherTarget())
        }
        templateCheck(send(kEventHotKeyPressed) == noErr, "global shortcut did not reach the dispatcher handler")
        templateCheck(send(kEventHotKeyPressed) == noErr && releases.isEmpty, "holding a global shortcut performed its action")
        templateCheck(send(kEventHotKeyReleased, signature: 0) != noErr && releases.isEmpty, "unrelated hotkey was handled")
        templateCheck(send(kEventHotKeyReleased) == noErr && releases == [chord], "registered release did not route its shortcut")
    }
}

private func messageTemplateModelTests(root: URL) throws {
    let store = MessageTemplateStore(file: root.appendingPathComponent("models/library.json"))
    var catalog = try store.load()
    templateCheck(catalog == MessageTemplateCatalog(), "new library was not empty")
    let exact = "Проверь TASK-142\n\n@Taskflow  \n"
    let review = MessageTemplate(title: "  Ревью  ", text: exact, slot: 2)
    try catalog.save(review)
    let other = MessageTemplate(title: "Проверка", text: "другой текст")
    try catalog.save(other)
    templateCheck(catalog.matching("ревью task-142").map(\.id) == [review.id], "search missed title and multiline content")
    templateCheck(catalog.matching("").map(\.id) == [review.id, other.id], "all templates or fixed slot missing")
    checkTemplateRefusal(.occupiedSlot) { try catalog.save(MessageTemplate(title: "B", text: "x", slot: 2)) }
    checkTemplateRefusal(.invalidTemplate) { try catalog.save(MessageTemplate(title: "B\nC", text: "x")) }
    checkTemplateRefusal(.invalidTemplate) { try catalog.save(MessageTemplate(title: "B", text: "  ")) }
    checkTemplateRefusal(.invalidTemplate) { try catalog.save(MessageTemplate(title: "B", text: String(repeating: "я", count: 32_769))) }
    checkTemplateRefusal(.invalidTemplate) { try catalog.save(MessageTemplate(title: "B", text: "x", slot: 6)) }
    let exactBoundary = MessageTemplate(title: String(repeating: "a", count: 100), text: String(repeating: "a", count: 65_536), slot: 5)
    try catalog.save(exactBoundary)
    catalog.shortcut = try TemplateShortcut(event: templateKey(" ", UInt16(kVK_Space), [.control, .shift]))
    templateCheck(catalog.shortcut?.label == "⌃⇧Пробел", "shortcut displayed the wrong chord")
    let bare = try TemplateShortcut(event: templateKey(";", UInt16(kVK_ANSI_Semicolon)))
    let function = try TemplateShortcut(event: templateKey("", UInt16(kVK_F9)))
    let shiftSpace = try TemplateShortcut(event: templateKey(" ", UInt16(kVK_Space), .shift))
    templateCheck(bare.label == ";" && function.label == "F9" && shiftSpace.label == "⇧Пробел", "non-alphanumeric key was not recorded")
    let oldJSON = try JSONSerialization.jsonObject(with: Data("{\"title\":\"old\",\"text\":\"body\",\"slot\":1}".utf8))
    var legacy = oldJSON as! [String: Any]
    legacy["id"] = UUID().uuidString
    let old = try JSONDecoder().decode(MessageTemplate.self, from: JSONSerialization.data(withJSONObject: legacy))
    templateCheck(old.panelKey?.label == "⌘1" && old.directShortcut == nil, "old favorite was not migrated")
    try catalog.save(MessageTemplate(title: "F9", text: "new", pickerShortcut: bare, directShortcut: function))
    checkTemplateRefusal(.pickerShortcutConflict) {
        try catalog.save(MessageTemplate(title: "Another", text: "new", pickerShortcut: bare))
    }
    checkTemplateRefusal(.globalShortcutConflict) {
        try catalog.save(MessageTemplate(title: "Another", text: "new", directShortcut: function))
    }
    try store.save(catalog)
    let loaded = try store.load()
    templateCheck(loaded == catalog && loaded.templates[0].text == exact && loaded.templates[0].title == "Ревью",
                  "persistence changed template text, title, slot or shortcut")
    try Data("invalid file".utf8).write(to: store.file)
    checkTemplateRefusal(.unreadableLibrary) { _ = try store.load() }
    let blocked = MessageTemplateStore(file: store.file.appendingPathComponent("library.json"))
    checkTemplateRefusal(.saveFailed) { try blocked.save(catalog) }
    let unchanged = try Data(contentsOf: store.file)
    templateCheck(unchanged == Data("invalid file".utf8), "failed persistence altered the original file")

    let first = try TemplateShortcut(event: templateKey("j", UInt16(kVK_ANSI_J), .control))
    let second = try TemplateShortcut(event: templateKey("k", UInt16(kVK_ANSI_K), .control))
    var unavailable = true
    var live: [TemplateShortcut] = []
    let binding = TemplateShortcutBinding { shortcut in
        guard !unavailable || shortcut == first else { throw MessageTemplateError.shortcutUnavailable }
        live.append(shortcut)
        return { live.removeAll { $0 == shortcut } }
    }
    try binding.replace(with: first) {}
    checkTemplateRefusal(.shortcutUnavailable) { try binding.replace(with: second) {} }
    templateCheck(live == [first], "collision removed the original shortcut")
    unavailable = false
    checkTemplateRefusal(.saveFailed) { try binding.replace(with: second) { throw MessageTemplateError.saveFailed } }
    templateCheck(live == [first], "persistence failure removed the original shortcut")
    try binding.replace(with: second) {}
    templateCheck(live == [second], "successful retry left the old binding active")
    let relabeled = TemplateShortcut(keyCode: second.keyCode, modifiers: second.modifiers, label: "⌃Л")
    try binding.replace(with: relabeled) {}
    templateCheck(live == [second] && binding.shortcut == relabeled, "changing keyboard layout reregistered the same chord")
    try binding.replace(with: nil) {}
    templateCheck(live.isEmpty, "cleared shortcut still registered")
}

private func messageTemplateClipboardTests() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = TemplateClipboard(board: board)
    let custom = NSPasteboard.PasteboardType("local.nosleep.test.bytes")
    let bytes = Data([0, 3, 255])
    let original = NSPasteboardItem()
    original.setString("Оригинал", forType: .string)
    original.setData(bytes, forType: custom)
    templateCheck(board.writeObjects([original]), "fixture could not write private pasteboard")
    try clipboard.stage("Шаблон\n")
    templateCheck(board.string(forType: .string) == "Шаблон\n", "template changed in private clipboard")
    checkTemplateRefusal(.insertionUnavailable) { try clipboard.stage("second") }
    clipboard.restore()
    templateCheck(board.string(forType: .string) == "Оригинал" && board.data(forType: custom) == bytes,
                  "restoration lost a representation of the old clipboard")
    try clipboard.stage("Шаблон")
    try clipboard.copy("Пользователь скопировал новое")
    clipboard.restore()
    templateCheck(board.string(forType: .string) == "Пользователь скопировал новое", "restoration erased a newer clipboard")
    let concealed = NSPasteboardItem()
    concealed.setString("test fixture", forType: .string)
    concealed.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    board.clearContents()
    templateCheck(board.writeObjects([concealed]), "could not set local protected fixture")
    checkTemplateRefusal(.insertionUnavailable) { try clipboard.stage("Шаблон") }
    templateCheck(board.string(forType: .string) == "test fixture", "concealed clipboard changed")
    board.clearContents()
    try clipboard.stage("Шаблон")
    clipboard.restore()
    templateCheck(board.string(forType: .string) == nil, "empty clipboard did not restore")
    guard let paste = TemplatePasteKeystroke() else { templateCheck(false, "could not create fixture paste keystroke"); return }
    for (event, type) in [(paste.down, CGEventType.keyDown), (paste.up, CGEventType.keyUp)] {
        templateCheck(event.type == type && event.flags == .maskCommand &&
                      event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_V),
                      "paste keystroke was not exactly Command-V down/up")
    }
}

private func saveTemplateWindow(_ window: NSWindow, to path: URL) throws {
    guard let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    let image = NSImage(size: view.bounds.size)
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        view.cacheDisplay(in: view.bounds, to: bitmap)
        image.lockFocus()
        let frame = NSRect(origin: .zero, size: view.bounds.size)
        NSColor.windowBackgroundColor.setFill()
        frame.fill()
        let foreground = NSImage(size: view.bounds.size)
        foreground.addRepresentation(bitmap)
        foreground.draw(in: frame)
        image.unlockFocus()
    }
    if let data = image.tiffRepresentation, let composed = NSBitmapImageRep(data: data) {
        try composed.representation(using: .png, properties: [:])?.write(to: path)
    }
}

private final class TemplateRowDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingSource: Any?
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint = .zero
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(source: NSTableView, item: NSPasteboardWriting) {
        draggingSource = source
        super.init()
        templateCheck(draggingPasteboard.writeObjects([item]), "could not write the isolated row drag")
    }

    deinit { draggingPasteboard.releaseGlobally() }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

private func messageTemplateOrderTests(root: URL) throws {
    let folder = root.appendingPathComponent("order")
    let file = folder.appendingPathComponent("library.json")
    let store = MessageTemplateStore(file: file)
    let platform = TemplateTestPlatform()
    let field = AXUIElementCreateApplication(102)
    platform.focus = TemplateFocus(pid: 102, window: field, element: field)
    let key = try TemplateShortcut(event: templateKey("", UInt16(kVK_F9)))
    let legacy = MessageTemplate(title: "Favorite", text: "shared favorite", slot: 2, directShortcut: key)
    let alpha = MessageTemplate(title: "Alpha", text: "Different")
    let beta = MessageTemplate(title: "Beta", text: "Another")
    let zulu = MessageTemplate(title: "Zulu", text: "shared last\nwith a second line")
    var catalog = MessageTemplateCatalog()
    for template in [zulu, beta, legacy, alpha] { try catalog.save(template) }
    try store.save(catalog)
    let legacyData = try Data(contentsOf: file)
    templateCheck(!String(decoding: legacyData, as: UTF8.self).contains("usesManualOrder"),
                  "fixture did not use the legacy library shape")

    var registrations: [TemplateShortcut] = []
    let controller = MessageTemplateController(file: file, platform: platform, register: { shortcut in
        registrations.append(shortcut)
        return { }
    })
    controller.start()
    let settings = controller.settings
    defer { settings.close(); controller.picker.orderOut(nil) }
    let table = settings.table
    func checkSettings(_ name: String, row: Int, up: Bool, down: Bool) {
        templateCheck(table.selectedRow == row && settings.nameField.stringValue == name,
                      "settings lost the moved row or displayed the wrong template")
        templateCheck(settings.moveUpButton.isEnabled == up && settings.moveDownButton.isEnabled == down,
                      "move controls did not respect the list boundary")
    }
    let empty = MessageTemplateSettings(catalog: MessageTemplateCatalog())
    defer { empty.close() }
    templateCheck(!empty.moveUpButton.isEnabled && !empty.moveDownButton.isEnabled, "empty list enabled a move")
    templateCheck(controller.catalog.matching("").map(\.id) == [legacy.id, alpha.id, beta.id, zulu.id],
                  "legacy display order changed before moving")
    checkSettings("Favorite", row: 0, up: false, down: true)
    let firstItem = settings.tableView(table, pasteboardWriterForRow: 0)!
    let firstDrag = TemplateRowDrag(source: table, item: firstItem)
    templateCheck(settings.tableView(table, validateDrop: firstDrag, proposedRow: 1, proposedDropOperation: .above).isEmpty,
                  "a no-op drop was offered")
    templateCheck(!settings.tableView(table, acceptDrop: firstDrag, row: 1, dropOperation: .above),
                  "settings accepted a no-op drop")
    let untouched = try Data(contentsOf: file)
    templateCheck(untouched == legacyData, "a no-op drop rewrote the catalog")

    settings.moveDownButton.performClick(nil)
    checkSettings("Favorite", row: 1, up: true, down: true)
    let afterMove = controller.catalog
    templateCheck(afterMove.templates == [alpha, legacy, beta, zulu], "move down did not save the displayed order")

    settings.nameField.stringValue = "Draft"
    settings.moveUpButton.performClick(nil)
    templateCheck(controller.catalog == afterMove && settings.nameField.stringValue == "Draft" &&
                  settings.feedback.stringValue.contains("текущие правки"), "a move lost a draft or changed the catalog")
    settings.nameField.stringValue = legacy.title

    let parked = root.appendingPathComponent("order-parked")
    try FileManager.default.moveItem(at: folder, to: parked)
    try Data().write(to: folder)
    settings.moveUpButton.performClick(nil)
    templateCheck(controller.catalog == afterMove && settings.feedback.stringValue == MessageTemplateError.saveFailed.localizedDescription,
                  "failed persistence changed the live order or hid the error")
    checkSettings("Favorite", row: 1, up: true, down: true)
    try FileManager.default.removeItem(at: folder)
    try FileManager.default.moveItem(at: parked, to: folder)
    settings.moveUpButton.performClick(nil)
    checkSettings("Favorite", row: 0, up: false, down: true)
    let retried = try store.load()
    templateCheck(retried.templates == [legacy, alpha, beta, zulu], "move retry did not persist")

    let otherDrag = TemplateRowDrag(source: NSTableView(), item: settings.tableView(table, pasteboardWriterForRow: 3)!)
    templateCheck(!settings.tableView(table, acceptDrop: otherDrag, row: 0, dropOperation: .above),
                  "drag from another table was accepted")
    let lastDrag = TemplateRowDrag(source: table, item: settings.tableView(table, pasteboardWriterForRow: 3)!)
    templateCheck(!settings.tableView(table, acceptDrop: lastDrag, row: -1, dropOperation: .above) &&
                  !settings.tableView(table, acceptDrop: lastDrag, row: 5, dropOperation: .above),
                  "out-of-bounds destination was accepted")
    let firstRow = table.rect(ofRow: 0)
    lastDrag.draggingLocation = table.convert(NSPoint(x: firstRow.midX, y: firstRow.minY + 2), to: nil)
    templateCheck(settings.tableView(table, validateDrop: lastDrag, proposedRow: 0, proposedDropOperation: .on) == .move &&
                  settings.tableView(table, acceptDrop: lastDrag, row: 0, dropOperation: .above),
                  "native table did not accept a move to the top")
    checkSettings("Zulu", row: 0, up: false, down: true)
    let favoriteItem = settings.tableView(table, pasteboardWriterForRow: 1)!
    let favoriteDrag = TemplateRowDrag(source: table, item: favoriteItem)
    templateCheck(settings.tableView(table, acceptDrop: favoriteDrag, row: 4, dropOperation: .above),
                  "native table did not accept a move past the last row")
    checkSettings("Favorite", row: 3, up: true, down: false)
    templateCheck(controller.catalog.templates == [zulu, alpha, beta, legacy] && registrations == [key],
                  "drag changed content or re-registered the saved shortcut")

    let reopened = MessageTemplateController(file: file, platform: platform, register: { _ in {} })
    reopened.start()
    defer { reopened.picker.orderOut(nil) }
    controller.showPicker()
    templateCheck(controller.picker.results == [zulu, alpha, beta, legacy], "the existing controller opened the picker in the wrong order")
    controller.picker.orderOut(nil)
    reopened.showPicker()
    let picker = reopened.picker
    templateCheck(picker.results == [zulu, alpha, beta, legacy], "manual order did not survive reopening")
    picker.search.stringValue = "shared"
    picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    templateCheck(picker.results == [zulu, legacy] && picker.preview.string == zulu.text,
                  "search did not keep the manual order and first preview")
    picker.insertSelection()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    templateCheck(platform.pastes == 1 && platform.destination.string == zulu.text,
                  "selecting the first reordered search result inserted the wrong message")
    reopened.handleGlobalShortcut(key)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    templateCheck(platform.pastes == 2 && platform.destination.string == zulu.text + legacy.text,
                  "the moved template lost its direct shortcut")
    reopened.showPicker()
    templateCheck(picker.useBinding(legacy.panelKey!), "the moved template lost its favorite key")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    templateCheck(platform.pastes == 3 && platform.destination.string.hasSuffix(legacy.text + legacy.text),
                  "the favorite key inserted the wrong message after moving")

    settings.addTemplate()
    settings.nameField.stringValue = "Aardvark"
    settings.textEditor.string = "New"
    settings.saveTemplate()
    checkSettings("Aardvark", row: 4, up: true, down: false)
    settings.nameField.stringValue = "Changed new title"
    settings.saveTemplate()
    let afterEdit = controller.catalog.matching("")
    templateCheck(Array(afterEdit.dropLast()) == [zulu, alpha, beta, legacy] && afterEdit.last?.title == "Changed new title",
                  "adding or editing a template resorted the manually ordered library")
    let afterDelete = try settings.onDelete?(alpha.id)
    templateCheck(afterDelete?.matching("").map(\.id) == [zulu.id, beta.id, legacy.id, afterEdit.last!.id],
                  "deleting an entry disturbed the remaining order")
    print("PASS: native row drag, move controls, storage failure and retry, reopened search and shortcut identity")
}

func messageTemplateTests(root: URL) throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    try messageTemplateModelTests(root: root)
    try messageTemplateClipboardTests()
    templateModifierGestureTests()
    templatePickerPositionTests()
    let platform = TemplateTestPlatform()
    let first = AXUIElementCreateApplication(100)
    let second = AXUIElementCreateApplication(101)
    let original = TemplateFocus(pid: 100, window: first, element: first)
    let movedField = TemplateFocus(pid: 100, window: first, element: second)
    let file = root.appendingPathComponent("fixture/library.json")
    let controller = MessageTemplateController(file: file, platform: platform, register: { _ in {} })
    let settings = controller.settings
    defer { controller.picker.orderOut(nil); settings.close() }
    templateCheck(controller.catalog.templates.isEmpty, "new native settings showed seeded messages")
    settings.nameField.stringValue = "Ревью задачи"
    let exact = "Вставь как текст\n\n@Taskflow  \n"
    settings.textEditor.string = exact
    let chord = templateKey(" ", UInt16(kVK_Space), [.control, .shift])
    let shortcut = try TemplateShortcut(event: chord)
    func allTemplateViews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allTemplateViews) }
    controller.showSettings()
    let permissionButtons = allTemplateViews(settings.contentView!).compactMap { $0 as? NSButton }.filter {
        ["Показать NoSleep в Finder", "Разрешения macOS…"].contains($0.title)
    }
    templateCheck(permissionButtons.count == 2 && permissionButtons.allSatisfy(\.isHiddenOrHasHiddenAncestor),
                  "permission buttons were shown after both system checks passed")
    platform.postingAllowed = false
    settings.refreshPermission()
    templateCheck(permissionButtons.allSatisfy { !$0.isHiddenOrHasHiddenAncestor }, "missing paste permission did not restore the buttons")
    platform.postingAllowed = true
    platform.allowed = false
    settings.refreshPermission()
    templateCheck(permissionButtons.allSatisfy { !$0.isHiddenOrHasHiddenAncestor }, "revoked Accessibility did not restore the buttons")
    platform.allowed = true
    settings.refreshPermission()
    func beginRecording(_ label: String) {
        let button = allTemplateViews(settings.contentView!).compactMap { $0 as? NSButton }.first {
            $0.accessibilityLabel() == "Записать клавишу: " + label
        }
        templateCheck(button != nil, "settings did not expose recorder: " + label)
        button?.performClick(nil)
    }
    func record(_ label: String, _ event: NSEvent) {
        beginRecording(label)
        settings.sendEvent(event)
    }
    beginRecording("Открыть панель")
    settings.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: settings))
    templateCheck(!settings.record(shortcut), "settings still captured a shortcut after losing focus")
    record("Открыть панель", chord)
    templateCheck(controller.catalog.shortcut == shortcut, "settings recorder did not save the requested panel shortcut")
    let direct = try TemplateShortcut(event: templateKey("", UInt16(kVK_F9)))
    let local = templateKey("/", UInt16(kVK_ANSI_Slash), .option)
    record("Вставить без панели", templateKey("", UInt16(kVK_F9)))
    record("Выбрать внутри панели", local)
    settings.saveTemplate()
    templateCheck(controller.catalog.templates.first?.directShortcut == direct &&
                  controller.catalog.templates.first?.panelKey?.label == "⌥/", "scoped bindings were not saved")
    settings.orderOut(nil)
    settings.addTemplate()
    settings.nameField.stringValue = "Проверка"
    let longPreview = "Проверить сборку " + String(repeating: "длинная строка для предпросмотра ", count: 25) + "\nПоследняя строка."
    settings.textEditor.string = longPreview
    let barePicker = templateKey(";", UInt16(kVK_ANSI_Semicolon))
    record("Выбрать внутри панели", barePicker)
    settings.saveTemplate()
    templateCheck(controller.catalog.templates.count == 2, "native settings did not save both templates")

    platform.focus = original
    if let screen = NSScreen.screens.first {
        platform.anchorBounds = CGRect(x: screen.visibleFrame.midX - 100, y: screen.visibleFrame.midY, width: 150, height: 24)
    }
    platform.destination.string = "до после"
    platform.destination.setSelectedRange(NSRange(location: 3, length: 0))
    controller.handleGlobalShortcut(shortcut)
    let picker = controller.picker
    templateCheck(picker.isVisible && picker.results.count == 2, "global-picker entry did not show all templates")
    if let anchor = platform.anchorBounds, let screen = NSScreen.screens.first {
        templateCheck(picker.frame.origin == MessageTemplatePicker.position(size: picker.frame.size, near: anchor, within: screen.visibleFrame),
                      "picker ignored the original field position")
    }
    controller.handleGlobalShortcut(shortcut)
    templateCheck(!picker.isVisible && platform.pastes == 0, "pressing the panel shortcut twice did not close the picker")
    controller.handleGlobalShortcut(shortcut)
    templateCheck(picker.firstResponder === picker.search.currentEditor() && picker.table.selectedRow == 0,
                  "picker did not focus search with the first result selected")
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        picker.appearance = NSAppearance(named: appearance)
        settings.appearance = NSAppearance(named: appearance)
        try saveTemplateWindow(picker, to: root.appendingPathComponent("picker-\(name).png"))
        try saveTemplateWindow(settings, to: root.appendingPathComponent("settings-\(name).png"))
    }
    picker.search.stringValue = "сборку"
    picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    templateCheck(picker.results.map(\.title) == ["Проверка"], "native search used the wrong results")
    templateCheck(picker.preview.string == longPreview && picker.preview.textContainer?.lineBreakMode == .byWordWrapping &&
                  picker.preview.enclosingScrollView?.hasVerticalScroller == true, "picker preview did not wrap and preserve the original text")
    if let layout = picker.preview.layoutManager, let container = picker.preview.textContainer,
       let scroll = picker.preview.enclosingScrollView {
        layout.ensureLayout(for: container)
        templateCheck(layout.usedRect(for: container).height > scroll.contentSize.height,
                      "long preview did not lay out its overflow below the visible region")
    }
    templateCheck(picker.performKeyEquivalent(with: local), "panel shortcut was not handled")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    templateCheck(platform.pastes == 1 && platform.destination.string == "до " + exact + "после",
                  "native picker did not preserve exact multiline insertion at the cursor")
    templateCheck(!picker.isVisible, "picker remained open after paste")

    controller.showPicker()
    platform.focus = movedField
    picker.sendEvent(local)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    templateCheck(platform.pastes == 1 && picker.isVisible, "changed field received a paste")
    templateCheck(picker.feedback.stringValue.contains("Исходное поле"), "refusal was not visible")
    picker.copySelection()
    templateCheck(platform.copies == [exact] && !picker.isVisible, "explicit copy fallback failed")

    platform.allowed = false
    platform.focus = original
    controller.showPicker()
    picker.sendEvent(local)
    templateCheck(platform.pastes == 1 && picker.feedback.stringValue == MessageTemplateError.permission.localizedDescription,
                  "paste bypassed denied permission")
    picker.copySelection()
    templateCheck(platform.copies == [exact, exact], "copy was tied to Accessibility permission")
    platform.allowed = true
    controller.showPicker()
    picker.sendEvent(local)
    picker.sendEvent(local)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    templateCheck(platform.pastes == 2, "retry duplicated or failed to insert")
    controller.showPicker()
    platform.temporaryFocusLosses = 1
    picker.insertButton.performClick(nil)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.17))
    templateCheck(platform.pastes == 3 && !picker.isVisible, "button did not recover when the original field refocused")
    controller.showPicker()
    picker.sendEvent(templateKey("\r", UInt16(kVK_Return)))
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
    templateCheck(platform.pastes == 4 && !picker.isVisible, "Return did not insert the selected template exactly once")
    controller.showPicker()
    platform.postingAllowed = false
    picker.insertButton.performClick(nil)
    templateCheck(platform.pastes == 4 && picker.isVisible && picker.feedback.stringValue.contains("⌘V"),
                  "missing event authorization was confused with focus or Accessibility")
    picker.copySelection()
    templateCheck(platform.copies == [exact, exact, exact], "copy was tied to paste event authorization")
    platform.postingAllowed = true
    controller.showPicker()
    platform.temporaryFocusLosses = 1
    platform.waitingAllowed = false
    picker.insertButton.performClick(nil)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.17))
    templateCheck(platform.pastes == 4 && picker.isVisible, "lost app focus triggered an insertion retry")
    picker.orderOut(nil)
    controller.handleGlobalShortcut(direct)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
    templateCheck(platform.pastes == 5 && !picker.isVisible, "global direct shortcut did not insert without opening the picker")
    platform.allowed = false
    controller.handleGlobalShortcut(direct)
    templateCheck(platform.pastes == 5 && picker.isVisible && picker.feedback.stringValue == MessageTemplateError.permission.localizedDescription,
                  "denied direct shortcut did not expose the selected template for copy")
    picker.copySelection()
    platform.allowed = true
    controller.showPicker()
    let barePickerShortcut = try TemplateShortcut(event: barePicker)
    templateCheck(!picker.useBinding(barePickerShortcut), "bare picker key swallowed text in the search field")
    picker.makeFirstResponder(picker.table)
    templateCheck(picker.useBinding(barePickerShortcut), "bare picker key did not select from the list")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
    templateCheck(platform.pastes == 6 && !picker.isVisible, "bare picker key did not insert exactly once")
    let dragPanel = TemplatePermissionPanel()
    let dragBoard = NSPasteboard.withUniqueName()
    defer { dragBoard.releaseGlobally() }
    templateCheck(dragBoard.writeObjects([dragPanel.icon.pasteboardWriter()]), "permission icon could not write a file drag")
    let dragged = dragBoard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    templateCheck(dragged?.map(\.path) == [Bundle.main.bundleURL.path], "permission drag did not carry the exact app URL")
    templateCheck(dragPanel.icon.image?.representations.contains {
        $0 is NSBitmapImageRep && $0.pixelsWide >= 128
    } == true, "permission drag icon was not rasterized at full resolution")
    try saveTemplateWindow(dragPanel, to: root.appendingPathComponent("permission.png"))
    let reopened = MessageTemplateController(file: file, platform: platform, register: { _ in {} })
    templateCheck(reopened.catalog == controller.catalog && reopened.catalog.shortcut == shortcut,
                  "native settings were lost across launches")
    controller.showSettings()
    beginRecording("Открыть панель")
    settings.sendEvent(templateFlags(.command, key: kVK_Command))
    settings.sendEvent(templateFlags([.command, .option], key: kVK_Option))
    settings.sendEvent(templateFlags(.command, key: kVK_Option))
    templateCheck(controller.catalog.panelShortcut == shortcut, "settings saved the modifier chord before release")
    settings.sendEvent(templateFlags([], key: kVK_Command))
    let modifiers = TemplateShortcut.modifierChord(UInt32(cmdKey | optionKey))
    let modifierCatalog = try MessageTemplateStore(file: file).load()
    templateCheck(modifierCatalog.panelShortcut == modifiers && modifierCatalog.shortcut == nil,
                  "native settings did not persist a modifier-only panel shortcut")
    controller.handleGlobalShortcut(modifiers)
    templateCheck(picker.isVisible, "modifier-only shortcut did not open the picker")
    controller.handleGlobalShortcut(modifiers)
    templateCheck(!picker.isVisible, "modifier-only shortcut did not close the picker")
    try messageTemplateOrderTests(root: root)
    print("PASS: native templates, exact text, shortcut transaction, explicit copy and focus refusal")
}
