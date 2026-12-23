import Foundation
import SwiftUI

// MARK: - Отправленные письма (наклейка + трек-номер)

/// Письмо в списке «Отправленные»: наклейка сделана в приложении, трек-номер (РПО)
/// можно привязать сразу или позже (пустая строка — трек-номер ещё не привязан).
/// Статусы доставки берутся из раздела отслеживания по тому же трек-номеру.
struct SentLetter: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    /// Когда письмо сохранено в «Отправленные» (или привязан трек-номер).
    var createdAt: Date
    /// Пустая строка — трек-номер ещё не привязан.
    var barcode: String
    var sender: Contact
    var recipient: Contact
    /// Дата последней печати/сохранения PDF этой пары в приложении (из истории отправок).
    var labelDate: Date?
    var labelAction: ShipmentAction?

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, barcode, sender, recipient, labelDate, labelAction
    }
}

struct LettersFile: Codable {
    var letters: [SentLetter]
}

enum SentLettersStorage {
    static var fileURL: URL {
        TrackingStorage.dir.appendingPathComponent("letters.json")
    }

    static func load() -> [SentLetter] {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? Data(contentsOf: fileURL),
              let f = try? dec.decode(LettersFile.self, from: d) else { return [] }
        return f.letters
    }

    static func save(_ letters: [SentLetter]) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(LettersFile(letters: letters)) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

@MainActor
final class SentLettersStore: ObservableObject {
    @Published var letters: [SentLetter] = []
    @Published var selectedID: String?
    @Published var addError: String?

    init() {
        letters = SentLettersStorage.load()
        selectedID = letters.first?.id
    }

    var selected: SentLetter? { letters.first { $0.id == selectedID } }

    /// Сохранить письмо в «Отправленные» без трек-номера (кнопка на экране наклейки).
    /// Повторное сохранение той же наклейки не создаёт дубль.
    @discardableResult
    func save(sender: Contact, recipient: Contact, label: HistoryEntry?) -> SentLetter {
        if let i = letters.firstIndex(where: { l in
            l.barcode.isEmpty && l.sender.id == sender.id && l.recipient.id == recipient.id
        }) {
            if let d = label?.date, letters[i].labelDate != d {
                letters[i].labelDate = d
                letters[i].labelAction = label?.action
                save()
            }
            selectedID = letters[i].id
            return letters[i]
        }
        // Если у этой пары уже есть письмо (например, с привязанным трек-номером),
        // повторное «Сохранить в отправленных» не создаёт вторую запись.
        if let i = letters.firstIndex(where: { l in
            l.sender.id == sender.id && l.recipient.id == recipient.id
        }) {
            if let d = label?.date, letters[i].labelDate != d {
                letters[i].labelDate = d
                letters[i].labelAction = label?.action
                save()
            }
            selectedID = letters[i].id
            return letters[i]
        }
        let letter = SentLetter(
            createdAt: Date(),
            barcode: "",
            sender: sender,
            recipient: recipient,
            labelDate: label?.date,
            labelAction: label?.action
        )
        letters.insert(letter, at: 0)
        selectedID = letter.id
        save()
        return letter
    }

    /// Привязать трек-номер к наклейке (паре «отправитель → получатель»).
    /// Если передан `updating`, трек-номер привязывается к уже сохранённому письму
    /// (в том числе к сохранённому без трек-номера), а не создаёт новое.
    /// Возвращает письмо или nil; причина ошибки — в `addError`.
    @discardableResult
    func add(sender: Contact, recipient: Contact, rawBarcode: String, label: HistoryEntry?, updating letterID: String? = nil) -> SentLetter? {
        let code = PochtaTrackingClient.normalize(rawBarcode)
        if let err = PochtaTrackingClient.validate(code) {
            addError = err
            return nil
        }
        if let dup = letters.first(where: { $0.barcode == code && $0.id != letterID }) {
            addError = "Этот трек-номер уже привязан к письму: Кому — \(dup.recipient.name)."
            return nil
        }
        addError = nil
        if let letterID, let i = letters.firstIndex(where: { $0.id == letterID }) {
            letters[i].barcode = code
            selectedID = letters[i].id
            save()
            return letters[i]
        }
        let letter = SentLetter(
            createdAt: Date(),
            barcode: code,
            sender: sender,
            recipient: recipient,
            labelDate: label?.date,
            labelAction: label?.action
        )
        letters.insert(letter, at: 0)
        selectedID = letter.id
        save()
        return letter
    }

    /// Изменить трек-номер уже привязанного письма (кнопка «Редактировать трек-номер»).
    /// Возвращает обновлённое письмо или nil; причина ошибки — в `addError`.
    @discardableResult
    func editBarcode(letterID: String, rawBarcode: String) -> SentLetter? {
        let code = PochtaTrackingClient.normalize(rawBarcode)
        if let err = PochtaTrackingClient.validate(code) {
            addError = err
            return nil
        }
        if let dup = letters.first(where: { $0.barcode == code && $0.id != letterID }) {
            addError = "Этот трек-номер уже привязан к письму: Кому — \(dup.recipient.name)."
            return nil
        }
        guard let i = letters.firstIndex(where: { $0.id == letterID }) else {
            addError = "Письмо не найдено."
            return nil
        }
        addError = nil
        letters[i].barcode = code
        selectedID = letters[i].id
        save()
        return letters[i]
    }

    /// Снять трек-номер с письма (например, при удалении пункта из «Отслеживания писем»).
    /// Само письмо остаётся в «Истории отправок» раздела «Наклейки» — номер можно привязать снова.
    func clearBarcode(letterID: String) {
        guard let i = letters.firstIndex(where: { $0.id == letterID }) else { return }
        letters[i].barcode = ""
        save()
    }

    func remove(_ id: String) {
        letters.removeAll { $0.id == id }
        if selectedID == id { selectedID = letters.first?.id }
        save()
    }

    func select(_ id: String) {
        selectedID = id
    }

    private func save() {
        SentLettersStorage.save(letters)
    }
}

/// Сменить трек-номер письма и синхронно перенести его запись в отслеживании.
/// Возвращает текст ошибки для листа или nil при успехе.
@MainActor
func updateLetterBarcode(sent: SentLettersStore,
                         tracking: TrackingStore,
                         letter: SentLetter,
                         rawBarcode: String) -> String? {
    let code = PochtaTrackingClient.normalize(rawBarcode)
    if let err = PochtaTrackingClient.validate(code) { return err }
    if sent.letters.contains(where: { $0.barcode == code && $0.id != letter.id }) {
        return "Этот трек-номер уже привязан к другому письму."
    }
    if code != letter.barcode, tracking.parcels.contains(where: { $0.barcode == code }) {
        return "Этот трек-номер уже есть в отслеживании."
    }
    guard let updated = sent.editBarcode(letterID: letter.id, rawBarcode: code) else {
        return sent.addError ?? "Не удалось изменить трек-номер."
    }
    if let err = tracking.replaceBarcode(from: letter.barcode, to: updated.barcode) {
        return err
    }
    tracking.selectedBarcode = updated.barcode
    sent.select(updated.id)
    return nil
}

/// Убрать письмо из «Отслеживания писем»: снять трек-номер и удалить запись
/// отслеживания, оставив письмо в «Истории отправок» раздела «Наклейки».
@MainActor
func removeLetterFromTracking(sent: SentLettersStore,
                              tracking: TrackingStore,
                              letter: SentLetter) {
    let wasSelected = sent.selectedID == letter.id
    let code = letter.barcode
    if !code.isEmpty { tracking.remove(code) }
    sent.clearBarcode(letterID: letter.id)
    guard wasSelected else { return }
    // Переводим выбор на следующий отслеживаемый пункт, чтобы карточка не «повисла».
    if let next = sent.letters.first(where: { !$0.barcode.isEmpty && tracking.parcel(for: $0.barcode) != nil }) {
        sent.select(next.id)
        tracking.selectedBarcode = next.barcode
    } else {
        let codes = Set(sent.letters.filter { !$0.barcode.isEmpty }.map { $0.barcode })
        let standalone = tracking.parcels.first { !codes.contains($0.barcode) } ?? tracking.parcels.first
        sent.selectedID = nil
        tracking.selectedBarcode = standalone?.barcode
    }
}
