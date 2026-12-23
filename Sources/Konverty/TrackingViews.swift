import SwiftUI
import AppKit

// MARK: - Боковая панель: «Отслеживание писем»

/// Раздел «Отслеживание писем»: письма, которым уже привязан трек-номер
/// (привязка — в «Наклейках»), и сторонние трек-номера, добавленные вручную.
struct MailSidebar: View {
    @EnvironmentObject var tracking: TrackingStore
    @EnvironmentObject var sent: SentLettersStore

    private enum EditTarget: Identifiable {
        case letter(SentLetter)
        case parcel(TrackedParcel)

        var id: String {
            switch self {
            case .letter(let l): return "letter-\(l.id)"
            case .parcel(let p): return "parcel-\(p.barcode)"
            }
        }
    }

    private enum DeleteTarget: Identifiable {
        case letter(SentLetter)
        case parcel(TrackedParcel)

        var id: String {
            switch self {
            case .letter(let l): return "letter-\(l.id)"
            case .parcel(let p): return "parcel-\(p.barcode)"
            }
        }

        var barcode: String {
            switch self {
            case .letter(let l): return l.barcode
            case .parcel(let p): return p.barcode
            }
        }
    }

    private enum MailSort: String, CaseIterable, Identifiable {
        case lastEventNewest
        case lastEventOldest
        case sentNewest
        case sentOldest

        var id: String { rawValue }

        var title: String {
            switch self {
            case .lastEventNewest: return "Последнее событие: новые"
            case .lastEventOldest: return "Последнее событие: старые"
            case .sentNewest: return "Дата отправки: новые"
            case .sentOldest: return "Дата отправки: старые"
            }
        }

        var usesLastEvent: Bool {
            self == .lastEventNewest || self == .lastEventOldest
        }

        var newestFirst: Bool {
            self == .lastEventNewest || self == .sentNewest
        }
    }

    private struct MailListItem: Identifiable {
        let id: String
        let letter: SentLetter?
        let parcel: TrackedParcel?
        let lastEventDate: Date?
        let sentDate: Date?
    }

    @State private var tokenDraft = ""
    @State private var editingToken = false
    @State private var showAddTrack = false
    @State private var pendingDelete: DeleteTarget?
    @State private var editTarget: EditTarget?
    @AppStorage("mailListSort") private var sortRaw = MailSort.lastEventNewest.rawValue

    private var sort: MailSort {
        MailSort(rawValue: sortRaw) ?? .lastEventNewest
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Отслеживание писем")
                    .font(.system(size: 17, weight: .semibold))
                Text("Письма и трек-номера · API Почты России")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Button {
                    showAddTrack = true
                } label: {
                    Label("Добавить трек-номер", systemImage: "plus")
                        .font(.system(size: 11.5))
                }
                .controlSize(.small)
                .padding(.top, 7)
                .help("Добавить сторонний трек-номер и запросить статус")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    tokenSection
                    listSection
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
        .confirmationDialog(
            pendingDelete.map { "Удалить \($0.barcode) из отслеживания?" } ?? "Удалить из отслеживания?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                switch pendingDelete {
                case .letter(let letter):
                    removeLetterFromTracking(sent: sent, tracking: tracking, letter: letter)
                case .parcel(let parcel):
                    tracking.remove(parcel.barcode)
                case nil:
                    break
                }
                pendingDelete = nil
            }
            Button("Отмена", role: .cancel) { pendingDelete = nil }
        } message: {
            switch pendingDelete {
            case .letter:
                Text("Письмо останется в «Истории отправок» раздела «Наклейки» без трек-номера — его можно привязать снова.")
            default:
                Text("Статус и история операций по этому номеру будут удалены.")
            }
        }
        .sheet(item: $editTarget) { target in
            switch target {
            case .letter(let letter):
                EditTrackSheet(
                    currentBarcode: letter.barcode,
                    senderLine: "От: \(letter.sender.name)",
                    recipientLine: "Кому: \(letter.recipient.name)"
                ) { raw in
                    updateLetterBarcode(sent: sent, tracking: tracking, letter: letter, rawBarcode: raw)
                }
            case .parcel(let parcel):
                EditTrackSheet(
                    currentBarcode: parcel.barcode,
                    senderLine: parcelPersonName(parcel.sender).isEmpty ? nil : "От: \(parcelPersonName(parcel.sender))",
                    recipientLine: parcelPersonName(parcel.recipient).isEmpty ? nil : "Кому: \(parcelPersonName(parcel.recipient))"
                ) { raw in
                    if let err = tracking.replaceBarcode(from: parcel.barcode, to: raw) { return err }
                    sent.selectedID = nil
                    return nil
                }
            }
        }
        .sheet(isPresented: $showAddTrack) {
            StandaloneTrackSheet()
                .environmentObject(sent)
                .environmentObject(tracking)
        }
        .task {
            await tracking.refreshMissingAcceptanceDates()
        }
    }

    // MARK: Токен

    @ViewBuilder
    private var tokenSection: some View {
        if tracking.hasToken && !editingToken {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .font(.system(size: 10))
                    .foregroundColor(accent)
                Text("Токен API сохранён")
                    .font(.system(size: 11.5))
                Spacer()
                Button("Изменить") {
                    tokenDraft = ""
                    editingToken = true
                }
                .buttonStyle(.link)
                .font(.system(size: 10.5))
                Button("Удалить") { tracking.clearToken() }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                    .help("Удалить сохранённый токен с этого Mac")
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("ТОКЕН API")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.6)
                SecureField("Вставьте токен из личного кабинета", text: $tokenDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { saveToken() }
                Text("Личный кабинет Почты России → Настройки → Токен API. Ключ хранится только на этом Mac.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if editingToken {
                        Button("Отмена") {
                            editingToken = false
                            tokenDraft = ""
                        }
                        .controlSize(.small)
                    }
                    Spacer()
                    Button("Сохранить токен") { saveToken() }
                        .controlSize(.small)
                        .disabled(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func saveToken() {
        let t = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        tracking.saveToken(t)
        tokenDraft = ""
        editingToken = false
    }

    // MARK: Объединённый список «Отправленные»

    private var listSection: some View {
        // Письма без трек-номера остаются в «Истории отправок» раздела «Наклейки»;
        // здесь — только письма с привязанным трек-номером и сторонние РПО.
        let letters = sent.letters.filter { !$0.barcode.isEmpty }
        let letterBarcodes = Set(letters.map { $0.barcode })
        let standalone = tracking.parcels.filter { !letterBarcodes.contains($0.barcode) }
        let letterItems = letters.map { letter -> MailListItem in
            let parcel = tracking.parcels.first { $0.barcode == letter.barcode }
            return MailListItem(
                id: "letter-\(letter.id)",
                letter: letter,
                parcel: parcel,
                lastEventDate: parcel?.statusDate,
                sentDate: parcel?.acceptedAt ?? letter.labelDate ?? letter.createdAt
            )
        }
        let standaloneItems = standalone.map { parcel -> MailListItem in
            MailListItem(
                id: "parcel-\(parcel.barcode)",
                letter: nil,
                parcel: parcel,
                lastEventDate: parcel.statusDate,
                sentDate: parcel.acceptedAt ?? parcel.addedAt
            )
        }
        let items = sortedItems(letterItems + standaloneItems)
        let total = items.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("ОТСЛЕЖИВАЕМЫЕ" + (total == 0 ? "" : " · \(total)"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.6)
                Spacer()
                if !tracking.parcels.isEmpty {
                    Button("Обновить все") {
                        Task { await tracking.refreshAll() }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                    .disabled(!tracking.hasToken)
                    .help(tracking.hasToken ? "Запросить статусы по всем отправлениям" : "Сначала укажите токен API")
                }
            }
            if total > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text("Сортировка")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                    Picker("", selection: $sortRaw) {
                        ForEach(MailSort.allCases) { option in
                            Text(option.title).tag(option.rawValue)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                }
                .help("Сортировка по дате последнего события или по дате отправки (приёма в отделении связи)")
            }
            if total == 0 {
                Text("Привяжите трек-номер к сохранённому письму в разделе «Наклейки» (кнопка «Привязать трек-номер» в «Истории отправок») или нажмите «Добавить трек-номер» выше для стороннего отправления.")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
            } else {
                VStack(spacing: 6) {
                    ForEach(items) { item in
                        if let letter = item.letter {
                            SentLetterRow(
                                letter: letter,
                                parcel: item.parcel,
                                isSelected: sent.selectedID == letter.id,
                                isLoading: tracking.loading.contains(letter.barcode),
                                onSelect: { selectLetter(letter) },
                                onRefresh: {
                                    Task { await tracking.refresh(letter.barcode) }
                                },
                                onEdit: { editTarget = .letter(letter) },
                                onDelete: { pendingDelete = .letter(letter) }
                            )
                        } else if let parcel = item.parcel {
                            ParcelRow(
                                parcel: parcel,
                                senderName: parcelPersonName(parcel.sender),
                                recipientName: parcelPersonName(parcel.recipient),
                                isSelected: sent.selectedID == nil && tracking.selectedBarcode == parcel.barcode,
                                isLoading: tracking.loading.contains(parcel.barcode),
                                onSelect: {
                                    sent.selectedID = nil
                                    tracking.select(parcel.barcode)
                                },
                                onRefresh: { Task { await tracking.refresh(parcel.barcode) } },
                                onEdit: { editTarget = .parcel(parcel) },
                                onDelete: { pendingDelete = .parcel(parcel) }
                            )
                        }
                    }
                }
            }
        }
    }

    private func sortedItems(_ items: [MailListItem]) -> [MailListItem] {
        let newest = sort.newestFirst
        let byEvent = sort.usesLastEvent
        return items.sorted { a, b in
            let x = byEvent ? a.lastEventDate : a.sentDate
            let y = byEvent ? b.lastEventDate : b.sentDate
            switch (x, y) {
            case (nil, nil):
                break
            case (nil, _):
                return false
            case (_, nil):
                return true
            case let (x?, y?):
                if x != y { return newest ? x > y : x < y }
            }
            return a.id < b.id
        }
    }

    private func selectLetter(_ letter: SentLetter) {
        sent.select(letter.id)
        if !letter.barcode.isEmpty {
            tracking.selectedBarcode = letter.barcode
            tracking.refreshIfTracked(letter.barcode)
        }
    }
}

// MARK: - Строка отправления

/// Имя из API иногда приходит целиком строчными («александронва ксения васильевна»).
/// Для показа делаем заглавные буквы, но не трогаем строки с кавычками, цифрами и знаками:
/// там может быть организация или инициалы.
func parcelPersonName(_ raw: String?) -> String {
    let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty else { return "" }
    let special = s.rangeOfCharacter(from: CharacterSet(charactersIn: "«»\"'()[]0123456789.,-–—/\\")) != nil
    if s == s.lowercased() && !special {
        return s.capitalized(with: Locale(identifier: "ru_RU"))
    }
    return s.prefix(1).uppercased() + s.dropFirst()
}

/// Строка «Подпись: значение» для списков — одна строка с усечением.
struct PersonLine: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label + ":")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .fixedSize()
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 11.5, weight: value.isEmpty ? .regular : .medium))
                .foregroundColor(value.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(value)
        }
    }
}

struct ParcelRow: View {
    let parcel: TrackedParcel
    let senderName: String
    let recipientName: String
    let isSelected: Bool
    let isLoading: Bool
    let onSelect: () -> Void
    let onRefresh: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var hovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                PersonLine(label: "От кого", value: senderName)
                PersonLine(label: "Кому", value: recipientName)
                HStack(spacing: 5) {
                    Text(parcel.barcode)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.7)
                    }
                    if let title = parcel.statusTitle, !title.isEmpty {
                        Text("· \(title)" + (parcel.statusDate.map { " \(TrackDate.formatShort($0))" } ?? ""))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(accent)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(title + (parcel.statusDate.map { " · \(TrackDate.formatShort($0))" } ?? ""))
                    }
                }
                if let err = parcel.lastError {
                    Text(err)
                        .font(.system(size: 10))
                        .foregroundColor(.red)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                } else if parcel.statusTitle == nil || parcel.statusTitle!.isEmpty {
                    Text(parcel.lastCheckedAt == nil
                         ? "Статус ещё не запрашивался"
                         : "Операций пока нет · проверено \(TrackDate.formatShort(parcel.lastCheckedAt))")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                if let accepted = parcel.acceptedAt {
                    Text("Принято в отделении · \(TrackDate.format(accepted))")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Button(action: onEdit) {
                    HStack(spacing: 3) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9, weight: .semibold))
                        Text("Редактировать трек-номер")
                            .font(.system(size: 10, weight: .medium))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundColor(accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(accent.opacity(0.12)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Изменить трек-номер этого отправления")
                .padding(.top, 2)
            }
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(hovered || isSelected ? accent : .secondary)
                .disabled(isLoading)
                .help("Обновить статус")
                .accessibilityLabel(Text("Обновить статус"))
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(hovered ? .red : .secondary)
                .help("Удалить из отслеживания")
                .accessibilityLabel(Text("Удалить из отслеживания"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? accent.opacity(0.8) : Color.secondary.opacity(hovered ? 0.45 : 0.2),
                              lineWidth: isSelected ? 1.3 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture { onSelect() }
        .onHover { hovered = $0 }
        .contextMenu {
            Button("Редактировать трек-номер…") { onEdit() }
            Button("Обновить статус") { onRefresh() }
            Button(role: .destructive) { onDelete() } label: { Text("Удалить из отслеживания") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Отправление \(parcel.barcode), от \(senderName), кому \(recipientName)"))
    }
}

// MARK: - Добавление стороннего трек-номера

/// Простой лист для добавления трек-номера в «Отслеживание писем»:
/// только поле номера и кнопки. Привязка к нашим наклейкам — в разделе «Наклейки».
struct StandaloneTrackSheet: View {
    @EnvironmentObject var tracking: TrackingStore
    @EnvironmentObject var sent: SentLettersStore
    @Environment(\.dismiss) private var dismiss

    @State private var barcode = ""
    @State private var errorText = ""
    @FocusState private var fieldFocused: Bool

    private var trimmed: String {
        barcode.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Добавить трек-номер")
                .font(.system(size: 16, weight: .semibold))
            TextField("14 цифр или RA123456789RU", text: $barcode)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .focused($fieldFocused)
                .onSubmit { submit() }
                .onChange(of: barcode) { _, _ in
                    if !errorText.isEmpty { errorText = "" }
                }
            if !errorText.isEmpty {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Отмена") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Добавить") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear {
            tracking.addError = nil
            fieldFocused = true
        }
    }

    private func submit() {
        guard !trimmed.isEmpty else { return }
        guard tracking.add(trimmed) else {
            errorText = tracking.addError ?? "Не удалось добавить трек-номер."
            return
        }
        let code = PochtaTrackingClient.normalize(trimmed)
        if let letter = sent.letters.first(where: { $0.barcode == code }) {
            sent.select(letter.id)
            tracking.selectedBarcode = code
        } else {
            sent.selectedID = nil
        }
        dismiss()
    }
}

// MARK: - Правая часть: карточка отправления

struct TrackingStage: View {
    @EnvironmentObject var tracking: TrackingStore
    @EnvironmentObject var sent: SentLettersStore
    @State private var confirmDelete = false
    @State private var editParcel: TrackedParcel?

    var body: some View {
        VStack(spacing: 0) {
            if let parcel = tracking.selectedParcel {
                header(parcel)
                Divider()
                ScrollView {
                    content(parcel)
                        .padding(18)
                        .frame(maxWidth: 900, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 38, weight: .light))
                        .foregroundColor(.secondary)
                    Text(hasAny ? "Выберите отправление в списке слева" : "Нет отправлений")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    Text(hasAny
                         ? "Статусы и история операций по выбранному отправлению появятся здесь."
                         : "Привяжите трек-номер к наклейке в разделе «Наклейки» или нажмите «Добавить трек-номер» в панели слева — статусы и история операций появятся здесь.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: tracking.selectedBarcode) {
            if let p = tracking.selectedParcel { tracking.refreshIfTracked(p.barcode) }
        }
        .confirmationDialog(
            tracking.selectedParcel.map { "Удалить \($0.barcode) из отслеживания?" } ?? "Удалить из отслеживания?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                if let p = tracking.selectedParcel { tracking.remove(p.barcode) }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Статус и история операций по этому номеру будут удалены.")
        }
        .sheet(item: $editParcel) { parcel in
            EditTrackSheet(
                currentBarcode: parcel.barcode,
                senderLine: parcelPersonName(parcel.sender).isEmpty ? nil : "От: \(parcelPersonName(parcel.sender))",
                recipientLine: parcelPersonName(parcel.recipient).isEmpty ? nil : "Кому: \(parcelPersonName(parcel.recipient))"
            ) { raw in
                if let err = tracking.replaceBarcode(from: parcel.barcode, to: raw) { return err }
                sent.selectedID = nil
                return nil
            }
        }
    }

    private var hasAny: Bool {
        !tracking.parcels.isEmpty || sent.letters.contains { !$0.barcode.isEmpty }
    }

    private func header(_ parcel: TrackedParcel) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(parcel.barcode)
                        .font(.system(size: 19, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(parcel.barcode, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .help("Скопировать трек-номер")
                }
                Text(parcel.statusTitle ?? (parcel.lastError != nil ? "Ошибка запроса" : "Статус не получен"))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(parcel.statusTitle == nil ? .secondary : accent)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if let checked = parcel.lastCheckedAt {
                    Text("Проверено \(TrackDate.format(checked))")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                HStack(spacing: 6) {
                    Button {
                        Task { await tracking.refresh(parcel.barcode) }
                    } label: {
                        HStack(spacing: 5) {
                            if tracking.loading.contains(parcel.barcode) {
                                ProgressView().controlSize(.small).scaleEffect(0.65)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("Обновить")
                        }
                    }
                    .controlSize(.regular)
                    .disabled(tracking.loading.contains(parcel.barcode) || !tracking.hasToken)
                    .help(tracking.hasToken ? "Запросить статус из API Почты России" : "Сначала укажите токен API слева")

                    Button {
                        editParcel = parcel
                    } label: {
                        Label("Редактировать трек-номер", systemImage: "pencil")
                    }
                    .controlSize(.regular)
                    .help("Изменить трек-номер этого отправления")

                    Button {
                        confirmDelete = true
                    } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                    .controlSize(.regular)
                    .help("Удалить этот пункт из отслеживания")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func content(_ parcel: TrackedParcel) -> some View {
        let detail = tracking.details[parcel.barcode]

        VStack(alignment: .leading, spacing: 16) {
            if let err = parcel.lastError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text(err)
                        .font(.system(size: 12))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }

            if let detail {
                if !detail.groups.contains(where: { !$0.events.isEmpty }) {
                    Text("Операций по отправлению пока нет — в базе Почты России его ещё не сканировали. Как только появится первая операция, нажмите «Обновить».")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } else if let current = detail.current {
                    HStack(spacing: 6) {
                        Text("Сейчас")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.secondary)
                            .kerning(0.5)
                        Text(current.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(accent)
                        if let d = current.date {
                            Text("· \(TrackDate.format(d))")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                infoCard(detail)
                eventsSection(detail)
            } else if tracking.loading.contains(parcel.barcode) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).scaleEffect(0.7)
                    Text("Запрашиваю статус…")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            } else if parcel.lastError == nil {
                Text(parcel.statusTitle != nil
                     ? "Подробности и история операций ещё не загружены — нажмите «Обновить»."
                     : "Статус ещё не запрашивался — нажмите «Обновить».")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
    }

    private func infoCard(_ d: ParcelDetail) -> some View {
        let pairs: [(String, String)] = [
            ("Отправитель", d.sender),
            ("Получатель", d.recipient),
            ("Индекс получателя", d.indexTo),
            ("Вес", d.weight.map { "\($0) г" } ?? ""),
            ("Вид", d.mailTypeText),
            ("Категория", d.mailCtgText),
            ("Город отправки", d.originCity),
            ("Город назначения", d.destinationCity),
        ].filter { !$0.1.isEmpty }
        if pairs.isEmpty { return AnyView(EmptyView()) }
        return AnyView(
            VStack(alignment: .leading, spacing: 10) {
                Text("ИНФОРМАЦИЯ ОБ ОТПРАВЛЕНИИ")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.6)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10, alignment: .leading)],
                          alignment: .leading, spacing: 10) {
                    ForEach(pairs, id: \.0) { label, value in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                            Text(value)
                                .font(.system(size: 12, weight: .medium))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        )
    }

    private func eventsSection(_ d: ParcelDetail) -> some View {
        let events = d.events
        if events.isEmpty { return AnyView(EmptyView()) }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                Text("ОПЕРАЦИИ · \(events.count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.6)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        TrackEventRow(event: event, isLast: index == events.count - 1)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            }
        )
    }
}

struct TrackEventRow: View {
    let event: TrackEvent
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Circle()
                    .fill(accent.opacity(0.85))
                    .frame(width: 7, height: 7)
                    .padding(.top, 4)
                if !isLast {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.25))
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 2)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.humanStatus)
                    .font(.system(size: 12.5, weight: .medium))
                if let op = event.operationStatus, op != event.humanStatus {
                    Text(op)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                let details = [event.city, event.index, event.description]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !details.isEmpty {
                    Text(details)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Text(TrackDate.format(event.date))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 5)
    }
}
