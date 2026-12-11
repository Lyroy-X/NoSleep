import Foundation
import Carbon

struct MessageTemplate: Codable, Equatable, Identifiable {
    let id: UUID
    var title: String
    var text: String
    var slot: Int?
    var pickerShortcut: TemplateShortcut?
    var directShortcut: TemplateShortcut?

    init(id: UUID = UUID(), title: String = "", text: String = "", slot: Int? = nil,
         pickerShortcut: TemplateShortcut? = nil, directShortcut: TemplateShortcut? = nil) {
        self.id = id
        self.title = title
        self.text = text
        self.slot = slot
        self.pickerShortcut = pickerShortcut
        self.directShortcut = directShortcut
    }

    var panelKey: TemplateShortcut? {
        if let pickerShortcut { return pickerShortcut }
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5]
        guard let slot, (1...digits.count).contains(slot) else { return nil }
        return TemplateShortcut(keyCode: UInt32(digits[slot - 1]), modifiers: UInt32(cmdKey), label: "⌘\(slot)")
    }
}

struct TemplateShortcut: Codable, Equatable {
    static let modifierKeyCode = UInt32.max
    struct Key: Hashable {
        let code: UInt32
        let modifiers: UInt32
    }
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String
    var key: Key { Key(code: keyCode, modifiers: modifiers) }
    var isModifierOnly: Bool { keyCode == Self.modifierKeyCode }
}

enum TemplateShortcutUse: Hashable {
    case openPanel
    case insert(UUID)
}

struct MessageTemplateCatalog: Codable, Equatable {
    static let favoriteSlots = 1...5
    static let limit = 500
    var templates: [MessageTemplate] = []
    var shortcut: TemplateShortcut?
    private var modifierPanelShortcut: TemplateShortcut?
    private var usesManualOrder: Bool?

    var panelShortcut: TemplateShortcut? {
        get { modifierPanelShortcut ?? shortcut }
        set {
            shortcut = newValue?.isModifierOnly == true ? nil : newValue
            modifierPanelShortcut = newValue?.isModifierOnly == true ? newValue : nil
        }
    }

    var globalShortcuts: [TemplateShortcutUse: TemplateShortcut] {
        var result: [TemplateShortcutUse: TemplateShortcut] = [:]
        result[.openPanel] = panelShortcut
        for item in templates { result[.insert(item.id)] = item.directShortcut }
        return result
    }

    private func displayOrder(_ items: [MessageTemplate]) -> [MessageTemplate] {
        guard usesManualOrder != true else { return items }
        return items.sorted { left, right in
            if left.slot != right.slot { return (left.slot ?? .max) < (right.slot ?? .max) }
            if (left.panelKey != nil) != (right.panelKey != nil) { return left.panelKey != nil }
            let order = left.title.localizedStandardCompare(right.title)
            return order == .orderedSame ? left.id.uuidString < right.id.uuidString : order == .orderedAscending
        }
    }

    func matching(_ input: String) -> [MessageTemplate] {
        let terms = input.split(whereSeparator: \.isWhitespace)
        return displayOrder(templates.filter { template in
            terms.allSatisfy {
                template.title.localizedStandardContains(String($0)) || template.text.localizedStandardContains(String($0))
            }
        })
    }

    mutating func move(_ id: UUID, before destination: UUID?) -> Bool {
        var ordered = displayOrder(templates)
        guard let source = ordered.firstIndex(where: { $0.id == id }) else { return false }
        let insertion: Int
        if let destination {
            guard let index = ordered.firstIndex(where: { $0.id == destination }) else { return false }
            insertion = index
        } else {
            insertion = ordered.count
        }
        guard insertion != source, insertion != source + 1 else { return false }
        let entry = ordered.remove(at: source)
        ordered.insert(entry, at: insertion > source ? insertion - 1 : insertion)
        templates = ordered
        usesManualOrder = true
        return true
    }

    mutating func save(_ entry: MessageTemplate) throws {
        var entry = entry
        entry.title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.valid(entry) else { throw MessageTemplateError.invalidTemplate }
        guard !templates.contains(where: { $0.id != entry.id && entry.slot != nil && $0.slot == entry.slot }) else {
            throw MessageTemplateError.occupiedSlot
        }
        if let index = templates.firstIndex(where: { $0.id == entry.id }) {
            var candidate = self
            candidate.templates[index] = entry
            try candidate.validateShortcuts()
            self = candidate
        } else {
            guard templates.count < Self.limit else { throw MessageTemplateError.libraryFull }
            var candidate = self
            candidate.templates.append(entry)
            try candidate.validateShortcuts()
            self = candidate
        }
    }

    func validate() throws {
        let slots = templates.compactMap(\.slot)
        guard templates.count <= Self.limit, Set(templates.map(\.id)).count == templates.count,
              slots.count == Set(slots).count, templates.allSatisfy(Self.valid) else {
            throw MessageTemplateError.unreadableLibrary
        }
        try validateShortcuts()
    }

    func validateShortcuts() throws {
        let globals = globalShortcuts.values
        let local = templates.compactMap(\.panelKey)
        guard Set(globals.map(\.key)).count == globals.count else { throw MessageTemplateError.globalShortcutConflict }
        guard Set(local.map(\.key)).count == local.count else { throw MessageTemplateError.pickerShortcutConflict }
        guard shortcut?.isModifierOnly != true, modifierPanelShortcut?.isModifierOnly != false,
              shortcut == nil || modifierPanelShortcut == nil,
              globals.allSatisfy(\.supported), local.allSatisfy(\.supported),
              local.allSatisfy({ !$0.isModifierOnly }),
              templates.allSatisfy({ $0.directShortcut?.isModifierOnly != true }) else {
            throw MessageTemplateError.invalidShortcut
        }
    }

    private static func valid(_ entry: MessageTemplate) -> Bool {
        !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        entry.title.count <= 100 && !entry.title.contains(where: \.isNewline) &&
        !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        entry.text.utf8.count <= 65_536 && (entry.slot.map(favoriteSlots.contains) ?? true)
    }
}

enum MessageTemplateError: LocalizedError {
    case invalidTemplate, occupiedSlot, libraryFull, unreadableLibrary, saveFailed
    case invalidShortcut, shortcutUnavailable, globalShortcutConflict, pickerShortcutConflict
    case permission, pasteEventPermission, originalField, clipboardUnavailable, insertionUnavailable, copyFailed

    var errorDescription: String? {
        switch self {
        case .invalidTemplate:
            return "Укажите название в одну строку (до 100 символов) и текст (до 64 КБ)."
        case .occupiedSlot: return "Этот слот уже закреплён за другим шаблоном."
        case .libraryFull: return "В библиотеке уже 500 шаблонов."
        case .unreadableLibrary: return "Не удалось прочитать библиотеку шаблонов. Существующий файл сохранён."
        case .saveFailed: return "Не удалось сохранить шаблоны. Попробуйте ещё раз."
        case .invalidShortcut: return "Нажмите клавишу или сочетание, которое macOS передаёт приложению."
        case .shortcutUnavailable: return "macOS не зарегистрировала эту клавишу. Она может быть системной или уже занята."
        case .globalShortcutConflict: return "Эта глобальная клавиша уже назначена в NoSleep."
        case .pickerShortcutConflict: return "У другого шаблона уже есть эта клавиша внутри панели."
        case .permission: return "У этой копии NoSleep нет «Универсального доступа». Шаблон можно скопировать."
        case .pasteEventPermission: return "macOS не разрешила этой копии NoSleep отправить ⌘V. Проверьте разрешения."
        case .originalField: return "Исходное поле недоступно или изменилось. Поставьте в него курсор и вызовите панель снова."
        case .clipboardUnavailable: return "Не удалось безопасно сохранить буфер. Шаблон можно скопировать вручную."
        case .insertionUnavailable: return "Не удалось передать текст в это поле. Шаблон можно скопировать."
        case .copyFailed: return "Не удалось скопировать шаблон. Попробуйте ещё раз."
        }
    }
}

struct MessageTemplateStore {
    let file: URL

    func load() throws -> MessageTemplateCatalog {
        do {
            let catalog = try JSONDecoder().decode(MessageTemplateCatalog.self, from: Data(contentsOf: file))
            try catalog.validate()
            return catalog
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return MessageTemplateCatalog()
        } catch {
            throw MessageTemplateError.unreadableLibrary
        }
    }

    func save(_ catalog: MessageTemplateCatalog) throws {
        do {
            try catalog.validate()
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(catalog).write(to: file, options: .atomic)
        } catch {
            throw MessageTemplateError.saveFailed
        }
    }
}

final class TemplateShortcutBinding {
    typealias Registration = (_ shortcut: TemplateShortcut) throws -> () -> Void
    private let register: Registration
    private var removals: [TemplateShortcut.Key: () -> Void] = [:]
    private(set) var shortcuts: [TemplateShortcutUse: TemplateShortcut] = [:]
    var shortcut: TemplateShortcut? { shortcuts[.openPanel] }

    init(register: @escaping Registration) { self.register = register }
    deinit { removals.values.forEach { $0() } }

    func replace(with next: TemplateShortcut?, persist: () throws -> Void) throws {
        try replaceAll(with: next.map { [.openPanel: $0] } ?? [:], persist: persist)
    }

    func replaceAll(with next: [TemplateShortcutUse: TemplateShortcut], persist: () throws -> Void) throws {
        let retained = Set(next.values.map(\.key))
        guard retained.count == next.count else { throw MessageTemplateError.globalShortcutConflict }
        var added: [TemplateShortcut.Key: () -> Void] = [:]
        do {
            for shortcut in next.values where removals[shortcut.key] == nil {
                added[shortcut.key] = try register(shortcut)
            }
            try persist()
        } catch {
            added.values.forEach { $0() }
            throw error
        }
        for key in Array(removals.keys) where !retained.contains(key) { removals.removeValue(forKey: key)?() }
        for (key, undo) in added { removals[key] = undo }
        shortcuts = next
    }
}

struct TemplatePasteGate<Target: Equatable> {
    let authorized: () -> Bool
    let currentTarget: () -> Target?
    let performPaste: (_ text: String, _ target: Target) throws -> Void

    func insert(_ text: String, into original: Target?) throws {
        guard authorized() else { throw MessageTemplateError.permission }
        guard let original, currentTarget() == original else { throw MessageTemplateError.originalField }
        try performPaste(text, original)
    }
}
