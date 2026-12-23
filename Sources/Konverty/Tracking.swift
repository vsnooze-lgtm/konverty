import Foundation
import SwiftUI

// MARK: - Модели отслеживания

/// Сохранённая сводка по отправлению (обновляется после каждого запроса к API).
struct TrackedParcel: Identifiable, Codable, Equatable {
    var barcode: String
    var addedAt: Date
    var statusTitle: String?
    var statusCode: String?
    var statusDate: Date?
    /// Дата приёма в отделении связи (самое раннее событие по данным API).
    var acceptedAt: Date?
    var sender: String?
    var recipient: String?
    var indexTo: String?
    var weight: Int?
    var lastCheckedAt: Date?
    var lastError: String?

    var id: String { barcode }
}

struct TrackEvent: Identifiable {
    let id = UUID()
    let date: Date?
    let humanStatus: String
    let operationStatus: String?
    let city: String
    let index: String
    let description: String
    let weight: Int?
}

struct TrackGroup: Identifiable {
    let id = UUID()
    let title: String
    let code: String
    let date: Date?
    let direction: String
    let future: Bool
    let events: [TrackEvent]
}

struct ParcelDetail {
    var barcode: String = ""
    var mailTypeText: String = ""
    var mailCtgText: String = ""
    var mailRankText: String = ""
    var weight: Int?
    var sender: String = ""
    var recipient: String = ""
    var indexTo: String = ""
    var indexFrom: String = ""
    var originCity: String = ""
    var destinationCity: String = ""
    var groups: [TrackGroup] = []

    /// Группа, в которой отправление находится сейчас (последняя не будущая).
    var current: TrackGroup? {
        let past = groups.filter { !$0.future }
        return past.last ?? groups.first
    }

    /// Все операции в обратном хронологическом порядке.
    var events: [TrackEvent] {
        groups.flatMap { $0.events }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// Дата приёма в отделении связи: ищем соответствующую операцию,
    /// а если её нет — берём самое раннее событие в истории отправления.
    var acceptedAt: Date? {
        let acceptance = events.filter { e in
            let human = e.humanStatus.lowercased()
            let op = (e.operationStatus ?? "").lowercased()
            return human.contains("принято в отделении")
                || human.contains("принято в месте приема")
                || human.contains("принято в опс")
                || op == "прием" || op == "приём"
        }.compactMap(\.date).min()
        return acceptance ?? events.compactMap(\.date).min()
    }
}

enum TrackDate {
    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: s) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: s)
    }

    private static let out: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "dd.MM.yyyy HH:mm"
        return f
    }()

    private static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "dd.MM, HH:mm"
        return f
    }()

    static func format(_ d: Date?) -> String {
        guard let d else { return "" }
        return out.string(from: d)
    }

    static func formatShort(_ d: Date?) -> String {
        guard let d else { return "" }
        return short.string(from: d)
    }
}

// MARK: - Разбор ответа API

/// Ответ Почты России разбирается через JSONSerialization: документация допускает
/// как массив элементов, так и одиночный объект, а часть полей приходит null.
enum TrackParser {
    static func parse(data: Data, barcode: String) throws -> ParcelDetail {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw TrackingError.parsing(String(text.prefix(300)))
        }
        guard let dict = findItem(root) else {
            // пустой список — операций по отправлению ещё нет
            var empty = ParcelDetail()
            empty.barcode = barcode
            return empty
        }
        return item(from: dict, fallbackBarcode: barcode)
    }

    /// Находит объект отправления в произвольной обёртке ответа.
    private static func findItem(_ node: Any) -> [String: Any]? {
        if let arr = node as? [Any] {
            for el in arr {
                if let d = findItem(el) { return d }
            }
            return nil
        }
        guard let d = node as? [String: Any] else { return nil }
        if d["trackingItemOperationGroupStatuses"] != nil || d["barcode"] != nil {
            return d
        }
        for key in ["trackingItem", "item", "items", "result", "data"] {
            if let nested = d[key], let found = findItem(nested) { return found }
        }
        return nil
    }

    private static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    private static func int(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }

    private static func double(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private static func money(_ v: Any?) -> Double? {
        guard let m = v as? [String: Any] else { return nil }
        if let rub = m["rubleValue"] as? [String: Any] { return double(rub["value"]) }
        return double(m["value"])
    }

    private static func item(from d: [String: Any], fallbackBarcode: String) -> ParcelDetail {
        var p = ParcelDetail()
        p.barcode = str(d["barcode"]).isEmpty ? fallbackBarcode : str(d["barcode"])
        p.mailTypeText = str(d["mailTypeText"])
        p.mailCtgText = str(d["mailCtgText"])
        p.mailRankText = str(d["mailRankText"])
        p.weight = int(d["weight"])
        p.sender = str(d["sender"])
        p.recipient = str(d["recipient"])
        p.indexTo = str(d["indexTo"])
        p.indexFrom = str(d["indexFrom"])
        p.originCity = str(d["originCityName"])
        p.destinationCity = str(d["destinationCityName"])

        let rawGroups = d["trackingItemOperationGroupStatuses"] as? [Any] ?? []
        p.groups = rawGroups.compactMap { g in
            guard let gd = g as? [String: Any] else { return nil }
            let rawEvents = gd["originTrackingHistoryItems"] as? [Any] ?? []
            let events: [TrackEvent] = rawEvents.compactMap { e in
                guard let ed = e as? [String: Any] else { return nil }
                let status = str(ed["humanStatus"])
                let opStatus = str(ed["humanOperationStatus"])
                guard !status.isEmpty || !opStatus.isEmpty else { return nil }
                return TrackEvent(
                    date: TrackDate.parse(str(ed["date"])),
                    humanStatus: status.isEmpty ? opStatus : status,
                    operationStatus: opStatus.isEmpty ? nil : opStatus,
                    city: str(ed["cityName"]),
                    index: str(ed["index"]),
                    description: str(ed["description"]),
                    weight: int(ed["weight"])
                )
            }
            let title = str(gd["title"])
            let code = str(gd["code"])
            let date = TrackDate.parse(str(gd["date"])) ?? events.compactMap({ $0.date }).max()
            guard !title.isEmpty || !events.isEmpty else { return nil }
            return TrackGroup(
                title: title.isEmpty ? (events.first?.humanStatus ?? "") : title,
                code: code,
                date: date,
                direction: str(gd["direction"]),
                future: (gd["future"] as? Bool) ?? false,
                events: events
            )
        }
        return p
    }
}

// MARK: - Клиент API Почты России

enum TrackingError: LocalizedError {
    case noToken
    case badBarcode(String)
    case unauthorized(Int, String)
    case http(Int, String)
    case network(String)
    case parsing(String)

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "Не задан токен API. Вставьте его в поле «Токен API» в разделе «Отслеживание»."
        case .badBarcode(let msg):
            return msg
        case .unauthorized(let code, let body):
            var s = "Токен не принят сервисом (HTTP \(code)). Проверьте токен в настройках личного кабинета Почты России."
            if !body.isEmpty { s += " Ответ: \(body.prefix(200))" }
            return s
        case .http(let code, let body):
            var s = "Сервис отслеживания вернул ошибку HTTP \(code)."
            if !body.isEmpty { s += " Ответ: \(body.prefix(200))" }
            return s
        case .network(let msg):
            return "Нет связи с сервисом отслеживания: \(msg)"
        case .parsing(let msg):
            return "Не удалось разобрать ответ сервиса: \(msg)"
        }
    }
}

struct PochtaTrackingClient {
    let token: String

    private static let endpoint = "https://postapi.pochta.ru/tracking/api/external/v1/info"

    /// Убирает пробелы и приводит к верхнему регистру; неразрывные пробелы тоже отбрасываются.
    static func normalize(_ raw: String) -> String {
        raw.uppercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    /// Текст ошибки или nil, если трек-номер корректен.
    static func validate(_ code: String) -> String? {
        if code.isEmpty { return "Введите трек-номер." }
        if code.count == 14 && code.allSatisfy({ $0.isNumber }) { return nil }
        let chars = Array(code)
        if chars.count == 13 {
            let letters = { (c: Character) in c.isLetter && c.isASCII }
            let digits = { (c: Character) in c.isNumber && c.isASCII }
            if letters(chars[0]), letters(chars[1]),
               chars[2...10].allSatisfy(digits),
               letters(chars[11]), letters(chars[12]) {
                return nil
            }
        }
        return "Трек-номер должен состоять из 14 цифр (внутрироссийский) или 13 символов вида RA123456789RU (международный)."
    }

    private func request(barcode: String, headerStyle: Bool) -> URLRequest? {
        var comps = URLComponents(string: Self.endpoint)
        var items = [URLQueryItem(name: "language", value: "RU")]
        if !headerStyle { items.append(URLQueryItem(name: "barcodeList", value: barcode)) }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 25
        req.setValue("ApiKey \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if headerStyle { req.setValue(barcode, forHTTPHeaderField: "barcodeList") }
        return req
    }

    func fetch(barcode: String) async throws -> ParcelDetail {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TrackingError.noToken
        }
        // Параметр barcodeList в описании метода назван параметром запроса;
        // если сервис его не принимает в query, повторяем запрос с тем же именем в заголовке.
        do {
            return try await send(barcode: barcode, headerStyle: false)
        } catch TrackingError.http(let code, _) where code == 400 || code == 422 {
            return try await send(barcode: barcode, headerStyle: true)
        }
    }

    private func send(barcode: String, headerStyle: Bool) async throws -> ParcelDetail {
        guard let req = request(barcode: barcode, headerStyle: headerStyle) else {
            throw TrackingError.network("не удалось собрать URL запроса")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw TrackingError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data, encoding: .utf8) ?? ""
        if status == 401 || status == 403 {
            throw TrackingError.unauthorized(status, body)
        }
        if !(200..<300).contains(status) {
            throw TrackingError.http(status, body)
        }
        return try TrackParser.parse(data: data, barcode: barcode)
    }
}

// MARK: - Локальное хранилище настроек и списка

enum TrackingStorage {
    static var dir: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("KonvertyTracking", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static var parcelsURL: URL { dir.appendingPathComponent("tracking.json") }
    static var settingsURL: URL { dir.appendingPathComponent("settings.json") }

    private struct Settings: Codable {
        var token: String?
    }

    static func loadToken() -> String? {
        guard let d = try? Data(contentsOf: settingsURL),
              let s = try? JSONDecoder().decode(Settings.self, from: d) else { return nil }
        let t = (s.token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// Токен сохраняется в settings.json с правами 0600 (только владелец).
    static func saveToken(_ token: String?) {
        let clean = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (clean?.isEmpty ?? true) ? nil : clean
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(Settings(token: value)) {
            try? data.write(to: settingsURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settingsURL.path)
        }
    }

    static func loadParcels() -> [TrackedParcel] {
        struct File: Codable { var parcels: [TrackedParcel] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? Data(contentsOf: parcelsURL),
              let f = try? dec.decode(File.self, from: d) else { return [] }
        return f.parcels
    }

    static func saveParcels(_ parcels: [TrackedParcel]) {
        struct File: Codable { var parcels: [TrackedParcel] }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(File(parcels: parcels)) {
            try? data.write(to: parcelsURL, options: .atomic)
        }
    }
}

// MARK: - Модель раздела «Отслеживание»

@MainActor
final class TrackingStore: ObservableObject {
    @Published var parcels: [TrackedParcel] = []
    @Published var token: String = ""
    @Published var selectedBarcode: String?
    @Published var details: [String: ParcelDetail] = [:]
    @Published var loading: Set<String> = []
    @Published var addError: String?

    /// Фоновое дозаполнение даты приёма выполняется один раз за запуск.
    private var acceptanceRefreshAttempted = false

    init() {
        token = TrackingStorage.loadToken() ?? ""
        parcels = TrackingStorage.loadParcels()
        selectedBarcode = parcels.first?.barcode
        // Отладочный офлайн-режим: POCHTA_TRACK_FIXTURE=<файл JSON> показывает разобранный
        // ответ API для первого отправления списка, без обращения к серверу.
        if let path = ProcessInfo.processInfo.environment["POCHTA_TRACK_FIXTURE"],
           let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let first = parcels.first,
           let detail = try? TrackParser.parse(data: data, barcode: first.barcode),
           let i = parcels.firstIndex(where: { $0.barcode == first.barcode }) {
            details[first.barcode] = detail
            parcels[i].lastError = nil
            parcels[i].lastCheckedAt = Date()
            if let cur = detail.current {
                parcels[i].statusTitle = cur.title
                parcels[i].statusCode = cur.code
                parcels[i].statusDate = cur.date
            }
            if let accepted = detail.acceptedAt { parcels[i].acceptedAt = accepted }
            if !detail.sender.isEmpty { parcels[i].sender = detail.sender }
            if !detail.recipient.isEmpty { parcels[i].recipient = detail.recipient }
            if !detail.indexTo.isEmpty { parcels[i].indexTo = detail.indexTo }
            if let w = detail.weight { parcels[i].weight = w }
        }
    }

    var hasToken: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var selectedParcel: TrackedParcel? { parcels.first { $0.barcode == selectedBarcode } }

    func parcel(for barcode: String) -> TrackedParcel? {
        parcels.first { $0.barcode == barcode }
    }

    /// Обновить статус отправления из раздела «Отправленные», если его трек-номер
    /// уже есть в списке отслеживания. Удалённые вручную записи не возвращаем:
    /// пользователь сам решает, следить за доставкой или нет.
    func refreshIfTracked(_ code: String) {
        guard let p = parcel(for: code) else { return }
        let stale = p.lastCheckedAt.map { Date().timeIntervalSince($0) > 600 } ?? true
        if details[code] == nil || stale {
            Task { await refresh(code) }
        }
    }

    func saveToken(_ draft: String) {
        let clean = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        token = clean
        TrackingStorage.saveToken(clean)
        acceptanceRefreshAttempted = false
    }

    func clearToken() {
        token = ""
        TrackingStorage.saveToken(nil)
        acceptanceRefreshAttempted = false
    }

    /// Добавить трек-номер в список. Возвращает true, если запись создана.
    @discardableResult
    func add(_ raw: String) -> Bool {
        let code = PochtaTrackingClient.normalize(raw)
        if let err = PochtaTrackingClient.validate(code) {
            addError = err
            return false
        }
        addError = nil
        if let existing = parcels.first(where: { $0.barcode == code }) {
            selectedBarcode = existing.barcode
            Task { await refresh(code) }
            return true
        }
        let parcel = TrackedParcel(barcode: code, addedAt: Date())
        parcels.insert(parcel, at: 0)
        selectedBarcode = code
        save()
        Task { await refresh(code) }
        return true
    }

    /// Заменить трек-номер отслеживаемого отправления («Редактировать трек-номер»).
    /// Статус и детали сбрасываются и запрашиваются заново по новому номеру.
    /// Возвращает текст ошибки или nil при успехе; если старый номер не отслеживался —
    /// просто добавляет новый.
    @discardableResult
    func replaceBarcode(from old: String, to raw: String) -> String? {
        let code = PochtaTrackingClient.normalize(raw)
        if let err = PochtaTrackingClient.validate(code) { return err }
        if code == old { return nil }
        if parcels.contains(where: { $0.barcode == code }) {
            return "Этот трек-номер уже есть в отслеживании."
        }
        guard let i = parcels.firstIndex(where: { $0.barcode == old }) else {
            guard add(code) else { return addError ?? "Не удалось добавить трек-номер." }
            return nil
        }
        parcels[i] = TrackedParcel(barcode: code, addedAt: Date())
        details[old] = nil
        selectedBarcode = code
        save()
        Task { await refresh(code) }
        return nil
    }

    func remove(_ barcode: String) {
        parcels.removeAll { $0.barcode == barcode }
        details[barcode] = nil
        if selectedBarcode == barcode { selectedBarcode = parcels.first?.barcode }
        save()
    }

    func select(_ barcode: String) {
        selectedBarcode = barcode
        guard let p = parcels.first(where: { $0.barcode == barcode }) else { return }
        // при выборе подтягиваем свежие данные, если их нет или они старше 10 минут
        let stale = p.lastCheckedAt.map { Date().timeIntervalSince($0) > 600 } ?? true
        if details[barcode] == nil && (stale || p.lastError == nil) {
            Task { await refresh(barcode) }
        }
    }

    func refreshAll() async {
        for p in parcels {
            await refresh(p.barcode)
        }
    }

    /// Дозаполнить дату приёма для записей, сохранённых до её появления.
    /// Нужна для сортировки по дате отправки; выполняется один раз за запуск.
    func refreshMissingAcceptanceDates() async {
        guard hasToken, !acceptanceRefreshAttempted else { return }
        acceptanceRefreshAttempted = true
        for p in parcels where p.acceptedAt == nil {
            await refresh(p.barcode)
        }
    }

    @discardableResult
    func refresh(_ barcode: String) async -> Bool {
        guard parcels.contains(where: { $0.barcode == barcode }) else { return false }
        guard !loading.contains(barcode) else { return false }
        guard hasToken else {
            update(barcode) { $0.lastError = TrackingError.noToken.localizedDescription }
            return false
        }
        loading.insert(barcode)
        defer { loading.remove(barcode) }
        do {
            let client = PochtaTrackingClient(token: token)
            let detail = try await client.fetch(barcode: barcode)
            details[barcode] = detail
            update(barcode) { p in
                p.lastCheckedAt = Date()
                p.lastError = nil
                if let g = detail.current {
                    p.statusTitle = g.title
                    p.statusCode = g.code
                    p.statusDate = g.date
                }
                if let accepted = detail.acceptedAt { p.acceptedAt = accepted }
                if !detail.sender.isEmpty { p.sender = detail.sender }
                if !detail.recipient.isEmpty { p.recipient = detail.recipient }
                if !detail.indexTo.isEmpty { p.indexTo = detail.indexTo }
                if let w = detail.weight { p.weight = w }
            }
            save()
            return true
        } catch {
            update(barcode) { $0.lastError = error.localizedDescription }
            return false
        }
    }

    private func update(_ barcode: String, _ body: (inout TrackedParcel) -> Void) {
        guard let i = parcels.firstIndex(where: { $0.barcode == barcode }) else { return }
        body(&parcels[i])
        save()
    }

    private func save() {
        TrackingStorage.saveParcels(parcels)
    }
}