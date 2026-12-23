import AppKit
import Combine
import Foundation
import PDFKit
import UniformTypeIdentifiers

// MARK: - Адрес

/// Разбор старого однострочного/двухстрочного адреса на «город», «улица, дом» и «квартира/офис».
enum AddressParser {
    static func parse(_ raw: String) -> (city: String, street: String, unit: String) {
        let lines = raw.replacingOccurrences(of: "\r", with: "")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return ("", "", "") }

        // Прежняя вёрстка: первая строка — улица с квартирой, последняя — город.
        if lines.count >= 2 {
            let streetPart = lines.dropLast().joined(separator: ", ")
            let city = lines.last!
            let (street, unit) = splitUnit(streetPart)
            return (city, street, unit)
        }

        let tokens = lines[0].components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard tokens.count > 1 else { return (lines[0], "", "") }

        if let si = tokens.firstIndex(where: { isStreetStart($0) }) {
            let city = tokens[..<si].joined(separator: ", ")
            let rest = tokens[si...].joined(separator: ", ")
            let (street, unit) = splitUnit(rest)
            return (city, street, unit)
        }
        if let di = tokens.firstIndex(where: { isHouseStart($0) }), di > 0 {
            let streetIdx = di - 1
            let city = tokens[..<streetIdx].joined(separator: ", ")
            let rest = tokens[streetIdx...].joined(separator: ", ")
            let (street, unit) = splitUnit(rest)
            return (city, street, unit)
        }
        return (lines[0], "", "")
    }

    private static func splitUnit(_ s: String) -> (street: String, unit: String) {
        let tokens = s.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let ui = tokens.firstIndex(where: { isUnitStart($0) }) else {
            return (tokens.joined(separator: ", "), "")
        }
        let street = tokens[..<ui].joined(separator: ", ")
        let unit = tokens[ui...].joined(separator: ", ")
        return (street, unit)
    }

    private static func firstWord(_ token: String) -> String {
        let w = token.lowercased().split(separator: " ").first.map(String.init) ?? ""
        return w.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
    }

    private static let streetWords: Set<String> = [
        "ул", "улица", "пр", "пр-т", "просп", "проспект", "пер", "переулок",
        "пл", "площадь", "ш", "шоссе", "б-р", "бульвар", "наб", "набережная",
        "проезд", "пр-д", "туп", "тупик", "мкр", "микрорайон", "аллея",
        "тракт", "линия", "квартал", "тер", "территория",
    ]

    private static let unitWords: Set<String> = [
        "кв", "квартира", "оф", "офис", "помещ", "помещение", "комн", "комната",
        "каб", "кабинет", "а/я", "ящик", "абонентский",
    ]

    private static func isStreetStart(_ token: String) -> Bool {
        streetWords.contains(firstWord(token))
    }

    private static func isHouseStart(_ token: String) -> Bool {
        ["д", "дом"].contains(firstWord(token))
    }

    private static func isUnitStart(_ token: String) -> Bool {
        unitWords.contains(firstWord(token))
    }
}

// MARK: - Контакт

struct Contact: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var name: String
    var index: String
    /// Город (может включать регион): «г. Подольск, Московская область».
    var city: String
    /// Улица и дом: «ул. Мира, д. 10».
    var street: String
    /// Квартира, офис, помещение: «кв. 25».
    var unit: String

    init(id: String = UUID().uuidString, name: String, index: String,
         city: String = "", street: String = "", unit: String = "") {
        self.id = id
        self.name = name
        self.index = index
        self.city = city
        self.street = street
        self.unit = unit
    }

    /// Совместимость со старым форматом (одна строка адреса, как в веб-версии и в stress-тестах).
    init(id: String = UUID().uuidString, name: String, index: String, address: String) {
        let p = AddressParser.parse(address)
        self.init(id: id, name: name, index: index, city: p.city, street: p.street, unit: p.unit)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, index, city, street, unit
    }

    private struct LegacyKeys: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.index = (try? c.decode(String.self, forKey: .index)) ?? ""
        if let city = try? c.decode(String.self, forKey: .city) {
            self.city = city
            self.street = (try? c.decode(String.self, forKey: .street)) ?? ""
            self.unit = (try? c.decode(String.self, forKey: .unit)) ?? ""
        } else if let legacyContainer = try? decoder.container(keyedBy: LegacyKeys.self),
                  let key = LegacyKeys(stringValue: "address"),
                  let legacy = try? legacyContainer.decode(String.self, forKey: key) {
            let p = AddressParser.parse(legacy)
            self.city = p.city
            self.street = p.street
            self.unit = p.unit
        } else {
            self.city = ""
            self.street = ""
            self.unit = ""
        }
    }

    /// Строки адреса для печати: сначала улица с квартирой, затем город.
    var addressLines: [String] {
        var streetLine = street.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty {
            streetLine = streetLine.isEmpty ? u : streetLine + ", " + u
        }
        var lines: [String] = []
        if !streetLine.isEmpty { lines.append(streetLine) }
        let c = city.trimmingCharacters(in: .whitespacesAndNewlines)
        if !c.isEmpty { lines.append(c) }
        return lines
    }

    var address: String { addressLines.joined(separator: "\n") }

    /// Подпись в выпадающем списке.
    var pickerLabel: String {
        index.isEmpty ? name : "\(name) · \(index)"
    }

    func sameFields(as other: Contact) -> Bool {
        name == other.name && index == other.index && city == other.city
            && street == other.street && unit == other.unit
    }
}

enum ContactKind: String {
    case sender = "senders"
    case recipient = "recipients"

    var title: String { self == .sender ? "Отправитель" : "Получатель" }
    var nameLabel: String { self == .sender ? "От кого" : "Кому" }
    var addressLabel: String { self == .sender ? "Откуда" : "Куда" }
}

struct StoreFile: Codable {
    var senders: [Contact]
    var recipients: [Contact]
}

struct EditorState: Identifiable {
    let id = UUID()
    let kind: ContactKind
    let contact: Contact?   // nil — добавление нового
}

struct ValidationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

// MARK: - История отправок

enum ShipmentAction: String, Codable {
    case print
    case pdf
    /// Письмо сохранено кнопкой «Сохранить в отправленных» (трек-номер ещё не привязан).
    case saved

    var title: String {
        switch self {
        case .print: return "Печать"
        case .pdf: return "PDF"
        case .saved: return "Сохранено"
        }
    }
    var icon: String {
        switch self {
        case .print: return "printer"
        case .pdf: return "doc.text"
        case .saved: return "tray.and.arrow.down"
        }
    }
}

struct HistoryEntry: Identifiable, Codable {
    var id: String = UUID().uuidString
    var date: Date
    var action: ShipmentAction
    var sender: Contact
    var recipient: Contact
}

struct HistoryFile: Codable {
    var entries: [HistoryEntry]
}

// MARK: - Экспорт / импорт

/// Файл переноса: контакты + история в одном JSON.
struct BackupFile: Codable {
    var format: String?
    var version: Int?
    var exportedAt: String?
    var senders: [Contact]?
    var recipients: [Contact]?
    var history: [HistoryEntry]?

    init(senders: [Contact], recipients: [Contact], history: [HistoryEntry]) {
        self.format = "konverty-backup"
        self.version = 1
        self.exportedAt = ISO8601DateFormatter().string(from: Date())
        self.senders = senders
        self.recipients = recipients
        self.history = history
    }
}

struct ImportSummary {
    var addedSenders = 0
    var updatedSenders = 0
    var addedRecipients = 0
    var updatedRecipients = 0
    var addedHistory = 0

    var hasChanges: Bool {
        addedSenders + updatedSenders + addedRecipients + updatedRecipients + addedHistory > 0
    }

    var message: String {
        guard hasChanges else {
            return "Новых данных нет: все контакты и история из файла уже есть в приложении."
        }
        func line(_ title: String, _ added: Int, _ updated: Int) -> String {
            var s = "\(title): +\(added)"
            if updated > 0 { s += ", обновлено \(updated)" }
            return s
        }
        return [
            "Импорт завершён.",
            line("Отправители", addedSenders, updatedSenders),
            line("Получатели", addedRecipients, updatedRecipients),
            "История отправок: +\(addedHistory)",
        ].joined(separator: "\n")
    }
}

// MARK: - Модель

final class AppModel: ObservableObject {
    @Published var senders: [Contact] = []
    @Published var recipients: [Contact] = []
    @Published var selectedSenderID: String? { didSet { if oldValue != selectedSenderID { regenerate() } } }
    @Published var selectedRecipientID: String? { didSet { if oldValue != selectedRecipientID { regenerate() } } }
    @Published var history: [HistoryEntry] = []
    @Published var pdfData: Data?
    @Published var editor: EditorState?
    @Published var alertMessage: String?

    weak var pdfView: PDFView?
    private var storageURL: URL
    private var historyURL: URL
    private let historyLimit = 50

    init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("KonvertyTracking", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        storageURL = dir.appendingPathComponent("contacts.json")
        historyURL = dir.appendingPathComponent("history.json")
        // Форк «Конверты+» на первом запуске подхватывает контакты и историю основной
        // версии копированием — файлы рабочего приложения «Конверты» не изменяются.
        let base = appSupport.appendingPathComponent("Konverty", isDirectory: true)
        for name in ["contacts.json", "history.json"] {
            let src = base.appendingPathComponent(name)
            let dst = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: dst.path), fm.fileExists(atPath: src.path) {
                try? fm.copyItem(at: src, to: dst)
            }
        }
        load()
        loadHistory()
        selectedSenderID = senders.first?.id
        selectedRecipientID = recipients.first?.id
        regenerate()
    }

    var selectedSender: Contact? { senders.first { $0.id == selectedSenderID } }
    var selectedRecipient: Contact? { recipients.first { $0.id == selectedRecipientID } }

    // MARK: - Хранение контактов

    private func load() {
        let fm = FileManager.default
        var urls: [URL] = [storageURL]
        // перенос контактов из прежней веб-версии (Flask) — только если своего файла ещё нет
        if !fm.fileExists(atPath: storageURL.path) {
            let legacy = [
                "~/Desktop/BotGPT/Конверты (веб-версия Flask)/contacts.json",
                "~/Desktop/BotGPT/Конверты/contacts.json",
            ].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            urls.append(contentsOf: legacy)
        }
        for url in urls {
            if let data = try? Data(contentsOf: url),
               let store = try? JSONDecoder().decode(StoreFile.self, from: data) {
                senders = store.senders
                recipients = store.recipients
                if url != storageURL { save() }
                else { save() } // заодно переводим старый формат address → city/street/unit
                return
            }
        }
        // первый запуск — демонстрационные (вымышленные) контакты
        senders = [Contact(name: "Петров Пётр Петрович", index: "101000",
                           city: "г. Москва",
                           street: "ул. Примерная, д. 1", unit: "кв. 1")]
        recipients = [Contact(name: "Иванова Анна Сергеевна", index: "190000",
                              city: "г. Санкт-Петербург",
                              street: "ул. Тестовая, д. 2", unit: "")]
        save()
    }

    private func save() {
        let store = StoreFile(senders: senders, recipients: recipients)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(store) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    // MARK: - Хранение истории

    private func loadHistory() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: historyURL),
              let file = try? dec.decode(HistoryFile.self, from: data) else { return }
        history = Array(file.entries.prefix(historyLimit))
    }

    private func saveHistory() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(HistoryFile(entries: history)) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }

    private func recordShipment(_ action: ShipmentAction) {
        guard let s = selectedSender, let r = selectedRecipient else { return }
        // одна и та же пара не дублируется: последняя отправка поднимается наверх
        history.removeAll { $0.sender.id == s.id && $0.recipient.id == r.id }
        history.insert(HistoryEntry(date: Date(), action: action, sender: s, recipient: r), at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
        saveHistory()
    }

    /// Отметить в «Истории отправок», что письмо сохранено в отправленных (без трек-номера).
    func recordSaved() {
        recordShipment(.saved)
    }

    /// Последняя запись истории для пары «отправитель → получатель» (печать или PDF).
    func lastShipment(for sender: Contact, recipient: Contact) -> HistoryEntry? {
        history.first { $0.sender.id == sender.id && $0.recipient.id == recipient.id }
    }

    /// Вернуться к паре «отправитель → получатель» из истории.
    func repeatHistory(_ entry: HistoryEntry) {
        selectOrRestore(entry.sender, kind: .sender)
        selectOrRestore(entry.recipient, kind: .recipient)
        regenerate()
    }

    private func selectOrRestore(_ snapshot: Contact, kind: ContactKind) {
        switch kind {
        case .sender:
            if senders.contains(where: { $0.id == snapshot.id }) {
                selectedSenderID = snapshot.id
                return
            }
            if let match = senders.first(where: { $0.sameFields(as: snapshot) }) {
                selectedSenderID = match.id
                return
            }
            var restored = snapshot
            if restored.id.isEmpty || senders.contains(where: { $0.id == restored.id }) {
                restored.id = UUID().uuidString
            }
            senders.append(restored)
            save()
            selectedSenderID = restored.id
        case .recipient:
            if recipients.contains(where: { $0.id == snapshot.id }) {
                selectedRecipientID = snapshot.id
                return
            }
            if let match = recipients.first(where: { $0.sameFields(as: snapshot) }) {
                selectedRecipientID = match.id
                return
            }
            var restored = snapshot
            if restored.id.isEmpty || recipients.contains(where: { $0.id == restored.id }) {
                restored.id = UUID().uuidString
            }
            recipients.append(restored)
            save()
            selectedRecipientID = restored.id
        }
    }

    func deleteHistoryEntry(_ id: String) {
        history.removeAll { $0.id == id }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    // MARK: - Контакты

    func beginAdd(kind: ContactKind) {
        editor = EditorState(kind: kind, contact: nil)
    }

    func beginEdit(kind: ContactKind, contact: Contact) {
        editor = EditorState(kind: kind, contact: contact)
    }

    private func clean(name: String, index: String, city: String, street: String, unit: String)
        throws -> (String, String, String, String, String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let idx = index.components(separatedBy: .whitespacesAndNewlines).joined()
        let c = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let st = street.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else {
            throw ValidationError("Укажите имя или организацию (поле «От кого» / «Кому»).")
        }
        if !idx.isEmpty && !(idx.count == 6 && idx.allSatisfy { $0.isNumber }) {
            throw ValidationError("Индекс должен состоять ровно из 6 цифр (или оставьте поле пустым).")
        }
        guard n.count <= 200 else { throw ValidationError("Слишком длинное имя (максимум 200 символов).") }
        guard c.count <= 200 else { throw ValidationError("Слишком длинное название города (максимум 200 символов).") }
        guard st.count <= 300 else { throw ValidationError("Слишком длинная улица (максимум 300 символов).") }
        guard u.count <= 100 else { throw ValidationError("Слишком длинная квартира/офис (максимум 100 символов).") }
        return (n, idx, c, st, u)
    }

    func saveContact(kind: ContactKind, existing: Contact?, name: String, index: String,
                     city: String, street: String, unit: String) throws {
        let (n, idx, c, st, u) = try clean(name: name, index: index, city: city, street: street, unit: unit)
        if var old = existing {
            old.name = n; old.index = idx; old.city = c; old.street = st; old.unit = u
            if kind == .sender, let i = senders.firstIndex(where: { $0.id == old.id }) {
                senders[i] = old
                save(); regenerate()
            } else if kind == .recipient, let i = recipients.firstIndex(where: { $0.id == old.id }) {
                recipients[i] = old
                save(); regenerate()
            }
        } else {
            let contact = Contact(name: n, index: idx, city: c, street: st, unit: u)
            switch kind {
            case .sender:
                senders.append(contact)
                selectedSenderID = contact.id
            case .recipient:
                recipients.append(contact)
                selectedRecipientID = contact.id
            }
            save(); regenerate()
        }
    }

    func delete(kind: ContactKind, contact: Contact) {
        switch kind {
        case .sender:
            senders.removeAll { $0.id == contact.id }
            if selectedSenderID == contact.id { selectedSenderID = senders.first?.id }
        case .recipient:
            recipients.removeAll { $0.id == contact.id }
            if selectedRecipientID == contact.id { selectedRecipientID = recipients.first?.id }
        }
        save(); regenerate()
    }

    // MARK: - Экспорт / импорт (перенос на другой Mac)

    /// Папка «Конверты» в iCloud Drive (создаётся при экспорте).
    private func iCloudTransferFolder(create: Bool) -> URL? {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard fm.fileExists(atPath: root.path) else { return nil }
        let dir = root.appendingPathComponent("Конверты", isDirectory: true)
        if !create {
            return fm.fileExists(atPath: dir.path) ? dir : root
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func backupData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        let backup = BackupFile(senders: senders, recipients: recipients, history: history)
        return try enc.encode(backup)
    }

    func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json]
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "Конверты — данные \(df.string(from: Date())).json"
        panel.title = "Экспорт контактов и истории"
        panel.message = "Один файл с контактами и историей отправок. На втором Mac: «Импорт…»"
        panel.canCreateDirectories = true
        if let dir = iCloudTransferFolder(create: true) { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try backupData()
            try data.write(to: url, options: .atomic)
            alertMessage = """
            Экспортировано:
            отправителей — \(senders.count), получателей — \(recipients.count), история — \(history.count).

            Файл: \(url.path)
            """
        } catch {
            alertMessage = "Не удалось экспортировать: \(error.localizedDescription)"
        }
    }

    func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Импорт контактов и истории"
        panel.message = "Выберите файл, сохранённый кнопкой «Экспорт…» на другом Mac"
        if let dir = iCloudTransferFolder(create: false) { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let summary = try importBackup(from: url)
            alertMessage = summary.message
        } catch {
            alertMessage = "Не удалось импортировать файл: \(error.localizedDescription)"
        }
    }

    /// Влить контакты и историю из файла экспорта. Существующие данные не удаляются:
    /// новые добавляются, контакты с тем же id — обновляются, дубликаты пропускаются.
    @discardableResult
    func importBackup(from url: URL) throws -> ImportSummary {
        let data = try Data(contentsOf: url)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let incoming: BackupFile
        if let b = try? dec.decode(BackupFile.self, from: data), b.senders != nil || b.recipients != nil {
            incoming = b
        } else if let s = try? dec.decode(StoreFile.self, from: data) {
            // обычный contacts.json (в т.ч. из веб-версии со старым полем address)
            incoming = BackupFile(senders: s.senders, recipients: s.recipients, history: [])
        } else {
            throw ValidationError("Файл не похож на экспорт «Конвертов» — нужен JSON, сохранённый кнопкой «Экспорт…».")
        }

        var summary = ImportSummary()
        let s = mergeContacts(incoming.senders ?? [], into: &senders)
        summary.addedSenders = s.added; summary.updatedSenders = s.updated
        let r = mergeContacts(incoming.recipients ?? [], into: &recipients)
        summary.addedRecipients = r.added; summary.updatedRecipients = r.updated

        // История: без дублей по id и по совпадению «пара + действие + дата».
        var ids = Set(history.map { $0.id })
        var keys = Set(history.map { historyKey($0) })
        let sortedIncoming = (incoming.history ?? []).sorted { $0.date > $1.date }
        for var entry in sortedIncoming {
            if entry.id.isEmpty { entry.id = UUID().uuidString }
            if ids.contains(entry.id) || keys.contains(historyKey(entry)) { continue }
            history.append(entry)
            ids.insert(entry.id)
            keys.insert(historyKey(entry))
            summary.addedHistory += 1
        }
        if summary.addedHistory > 0 {
            history.sort { $0.date > $1.date }
            if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
        }

        if summary.hasChanges {
            save()
            saveHistory()
            if selectedSenderID == nil { selectedSenderID = senders.first?.id }
            if selectedRecipientID == nil { selectedRecipientID = recipients.first?.id }
            regenerate()
        }
        return summary
    }

    private func mergeContacts(_ incoming: [Contact], into list: inout [Contact]) -> (added: Int, updated: Int) {
        var added = 0, updated = 0
        for var c in incoming {
            c.name = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
            c.index = c.index.components(separatedBy: .whitespacesAndNewlines).joined()
            c.city = c.city.trimmingCharacters(in: .whitespacesAndNewlines)
            c.street = c.street.trimmingCharacters(in: .whitespacesAndNewlines)
            c.unit = c.unit.trimmingCharacters(in: .whitespacesAndNewlines)
            if c.name.isEmpty && c.index.isEmpty && c.city.isEmpty && c.street.isEmpty && c.unit.isEmpty {
                continue
            }
            if c.id.isEmpty { c.id = UUID().uuidString }
            if let i = list.firstIndex(where: { $0.id == c.id }) {
                if !list[i].sameFields(as: c) {
                    list[i] = c
                    updated += 1
                }
            } else if list.contains(where: { $0.sameFields(as: c) }) {
                continue // тот же контакт, но с другим id
            } else {
                list.append(c)
                added += 1
            }
        }
        return (added, updated)
    }

    private func contactKey(_ c: Contact) -> String {
        [c.name, c.index, c.city, c.street, c.unit].joined(separator: "\u{1F}")
    }

    private func historyKey(_ e: HistoryEntry) -> String {
        "\(e.date.timeIntervalSince1970)|\(e.action.rawValue)|\(contactKey(e.sender))|\(contactKey(e.recipient))"
    }

    // MARK: - PDF, печать, сохранение

    func regenerate() {
        guard let s = selectedSender, let r = selectedRecipient else {
            pdfData = nil
            return
        }
        pdfData = Layout.renderPDF(sender: s, recipient: r)
    }

    private func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = .landscape
        info.paperSize = NSSize(width: 595.28, height: 841.89) // A4, альбомная ориентация
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        return info
    }

    func printLabel() {
        guard let view = pdfView, pdfData != nil, view.window != nil, let doc = view.document else {
            alertMessage = "Сначала выберите отправителя и получателя."
            return
        }
        let info = printInfo()
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else {
            alertMessage = "Не удалось открыть окно печати."
            return
        }
        // в историю попадает только реально выполненная печать (отмена — не отправка)
        if op.run() {
            recordShipment(.print)
        }
        view.autoScales = true
    }

    func savePDF() {
        guard let data = pdfData else {
            alertMessage = "Сначала выберите отправителя и получателя."
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.pdf]
        panel.nameFieldStringValue = "Наклейка_на_конверт_A4.pdf"
        panel.title = "Сохранить PDF"
        panel.canCreateDirectories = true
        if let dir = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first {
            panel.directoryURL = dir
        }
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                recordShipment(.pdf)
            } catch {
                alertMessage = "Не удалось сохранить файл: \(error.localizedDescription)"
            }
        }
    }

    func revealContactsFile() {
        NSWorkspace.shared.activateFileViewerSelecting([storageURL])
    }
}
