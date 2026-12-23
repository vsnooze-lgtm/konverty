import SwiftUI

// MARK: - Раздел «Отправленные»: список писем

// MARK: - Строка письма

struct SentLetterRow: View {
    let letter: SentLetter
    let parcel: TrackedParcel?
    let isSelected: Bool
    let isLoading: Bool
    let onSelect: () -> Void
    let onRefresh: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var hovered = false
    private var hasBarcode: Bool { !letter.barcode.isEmpty }

    /// В разделе «Отслеживание писем» имена отправителя и получателя берём из API
    /// Почты России (как пришли, с точностью до регистра), а контакты наклейки —
    /// только запасной вариант, пока API не вернул имена.
    private var senderName: String { sentDisplayPerson(api: parcel?.sender, fallback: letter.sender.name) }
    private var recipientName: String { sentDisplayPerson(api: parcel?.recipient, fallback: letter.recipient.name) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                PersonLine(label: "От кого", value: senderName)
                PersonLine(label: "Кому", value: recipientName)
                if hasBarcode {
                    HStack(spacing: 5) {
                        Text(letter.barcode)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                        if isLoading {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.7)
                        }
                    }
                } else {
                    Text("Трек-номер не привязан")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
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
                .help("Изменить трек-номер этого письма")
                .padding(.top, 2)
                statusLine
                Text(cycleLine)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: onRefresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundColor(hovered || isSelected ? accent : .secondary)
            .disabled(isLoading || parcel == nil)
            .help(refreshHelp)
            .accessibilityLabel(Text("Обновить статус"))
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundColor(hovered || isSelected ? Color.red.opacity(0.85) : .secondary)
            .help("Удалить из отслеживания")
            .accessibilityLabel(Text("Удалить из отслеживания"))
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
                .disabled(parcel == nil)
            Button(role: .destructive) { onDelete() } label: { Text("Удалить из отслеживания") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(hasBarcode
                                 ? "Письмо \(letter.barcode), от \(senderName), кому \(recipientName)"
                                 : "Письмо без трек-номера, от \(senderName), кому \(recipientName)"))
    }

    private var refreshHelp: String {
        if !hasBarcode { return "Сначала привяжите трек-номер в разделе «Наклейки»" }
        if parcel == nil { return "Письмо не отслеживается — возобновите отслеживание в карточке письма" }
        return "Обновить статус"
    }

    @ViewBuilder
    private var statusLine: some View {
        if let p = parcel {
            if let err = p.lastError {
                Text(err)
                    .font(.system(size: 10.5))
                    .foregroundColor(.red)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let title = p.statusTitle, !title.isEmpty {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(accent)
                        .lineLimit(1)
                    if let d = p.statusDate {
                        Text("· \(TrackDate.formatShort(d))")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                Text(isLoading ? "Запрашиваю статус…" : "Статус ещё не запрошен")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
        } else if hasBarcode {
            Text("Не отслеживается")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
        } else {
            Text("Трек-номер не привязан")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
        }
    }

    private var cycleLine: String {
        var parts: [String] = []
        if let d = letter.labelDate {
            parts.append("Наклейка \(Self.dayFormatter.string(from: d))")
        } else {
            parts.append("Наклейка без даты")
        }
        if hasBarcode {
            if let accepted = parcel?.acceptedAt {
                parts.append("принято \(Self.dayFormatter.string(from: accepted))")
            } else {
                parts.append("трек \(Self.dayFormatter.string(from: letter.createdAt))")
            }
        } else {
            parts.append("трек не привязан")
        }
        return parts.joined(separator: " · ")
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "dd.MM.yy"
        return f
    }()
}

/// Имя из API Почты России для раздела отслеживания; если поле пустое — контакт наклейки.
func sentDisplayPerson(api: String?, fallback: String) -> String {
    let s = (api ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? fallback : parcelPersonName(s)
}

func sentDisplayIndex(api: String?, fallback: String) -> String {
    let s = (api ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? fallback : s
}

/// HistoryEntry для уже сохранённого письма — чтобы лист привязки трек-номера
/// показал дату наклейки.
func sentLetterLabelEntry(_ letter: SentLetter) -> HistoryEntry? {
    guard let d = letter.labelDate else { return nil }
    return HistoryEntry(date: d,
                        action: letter.labelAction ?? .print,
                        sender: letter.sender,
                        recipient: letter.recipient)
}

// MARK: - Карточка письма

struct SentStage: View {
    @EnvironmentObject var sent: SentLettersStore
    @EnvironmentObject var tracking: TrackingStore
    @State private var editTrack = false
    @State private var confirmRemoveTrack = false

    var body: some View {
        VStack(spacing: 0) {
            if let letter = sent.selected {
                header(letter)
                Divider()
                ScrollView {
                    content(letter)
                        .padding(18)
                        .frame(maxWidth: 900, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "paperplane")
                        .font(.system(size: 38, weight: .light))
                        .foregroundColor(.secondary)
                    Text("Нет отправленных писем")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    Text("Письма появляются здесь после привязки трек-номера в разделе «Наклейки» или после добавления стороннего трек-номера в разделе «Отслеживание писем».")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: sent.selectedID) {
            if let l = sent.selected, !l.barcode.isEmpty { tracking.refreshIfTracked(l.barcode) }
        }
        .sheet(isPresented: $editTrack) {
            if let letter = sent.selected {
                EditTrackSheet(
                    currentBarcode: letter.barcode,
                    senderLine: "От: \(letter.sender.name)",
                    recipientLine: "Кому: \(letter.recipient.name)"
                ) { raw in
                    updateLetterBarcode(sent: sent, tracking: tracking, letter: letter, rawBarcode: raw)
                }
            }
        }
        .confirmationDialog(
            sent.selected.map { "Удалить \($0.barcode) из отслеживания?" } ?? "Удалить из отслеживания?",
            isPresented: $confirmRemoveTrack,
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                if let letter = sent.selected {
                    removeLetterFromTracking(sent: sent, tracking: tracking, letter: letter)
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Письмо останется в «Истории отправок» раздела «Наклейки» без трек-номера — его можно привязать снова.")
        }
    }

    private func header(_ letter: SentLetter) -> some View {
        let parcel = letter.barcode.isEmpty ? nil : tracking.parcels.first { $0.barcode == letter.barcode }
        let recipientName = sentDisplayPerson(api: parcel?.recipient, fallback: letter.recipient.name)
        let senderName = sentDisplayPerson(api: parcel?.sender, fallback: letter.sender.name)
        let recipientIndex = sentDisplayIndex(api: parcel?.indexTo, fallback: letter.recipient.index)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Кому: \(recipientName)")
                    .font(.system(size: 19, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 6) {
                    Text("От: \(senderName)")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if !recipientIndex.isEmpty {
                        Text(recipientIndex)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.12)))
                            .foregroundColor(accent)
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if letter.barcode.isEmpty {
                    Text("Трек-номер не привязан")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(.secondary)
                } else {
                    if let p = tracking.parcels.first(where: { $0.barcode == letter.barcode }) {
                        Text(p.statusTitle ?? (p.lastError != nil ? "Ошибка запроса" : "Статус не получен"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(p.statusTitle == nil ? .secondary : accent)
                    } else {
                        Text("Не отслеживается")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        Button {
                            Task { await tracking.refresh(letter.barcode) }
                        } label: {
                            HStack(spacing: 5) {
                                if tracking.loading.contains(letter.barcode) {
                                    ProgressView().controlSize(.small).scaleEffect(0.65)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                                Text("Обновить")
                            }
                        }
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(tracking.loading.contains(letter.barcode) || !tracking.hasToken || tracking.parcel(for: letter.barcode) == nil)
                        .help(tracking.parcel(for: letter.barcode) == nil
                              ? "Письмо не отслеживается — возобновите отслеживание в карточке письма"
                              : (tracking.hasToken ? "Запросить статус из API Почты России" : "Сначала укажите токен API в разделе «Отслеживание писем»"))
                        Button {
                            editTrack = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "pencil")
                                Text("Редактировать трек-номер")
                            }
                        }
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Изменить трек-номер этого письма")
                        Button(role: .destructive) {
                            confirmRemoveTrack = true
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Удалить пункт из отслеживания; письмо останется в «Истории отправок» без трек-номера")
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func content(_ letter: SentLetter) -> some View {
        let parcel = letter.barcode.isEmpty ? nil : tracking.parcels.first { $0.barcode == letter.barcode }
        let detail = letter.barcode.isEmpty ? nil : tracking.details[letter.barcode]
        let isLoading = !letter.barcode.isEmpty && tracking.loading.contains(letter.barcode)

        VStack(alignment: .leading, spacing: 16) {
            cycleCard(letter, parcel: parcel)

            if let err = parcel?.lastError {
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
                eventsSection(detail, isLoading: isLoading)
            } else if isLoading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).scaleEffect(0.7)
                    Text("Запрашиваю статус…")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            } else if parcel == nil {
                if letter.barcode.isEmpty {
                    Text("Трек-номер ещё не привязан. Привяжите его к наклейке в разделе «Наклейки» — письмо начнёт отслеживаться.")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } else {
                    HStack(spacing: 8) {
                        Text("Трек-номер не добавлен в отслеживание.")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Button("Возобновить отслеживание") { tracking.add(letter.barcode) }
                            .buttonStyle(.link)
                            .font(.system(size: 12))
                            .disabled(!tracking.hasToken)
                    }
                }
            } else if parcel?.lastError == nil {
                Text("Статус ещё не запрашивался — нажмите «Обновить».")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: Полный цикл письма

    private func cycleCard(_ letter: SentLetter, parcel: TrackedParcel?) -> some View {
        let hasStatus = (parcel?.statusTitle?.isEmpty == false)
        let hasBarcode = !letter.barcode.isEmpty
        return HStack(alignment: .top, spacing: 0) {
            cycleStep(
                icon: "envelope.fill",
                title: "Наклейка",
                value: letter.labelDate.map { "\(letter.labelAction?.title ?? "Печать") · \(TrackDate.format($0))" } ?? "подготовлена",
                done: true
            )
            cycleArrow
            cycleStep(
                icon: "barcode",
                title: "Трек-номер",
                value: hasBarcode ? letter.barcode : "не привязан",
                done: hasBarcode,
                monoValue: hasBarcode
            )
            cycleArrow
            cycleStep(
                icon: "shippingbox.fill",
                title: "Доставка",
                value: hasBarcode ? (parcel?.statusTitle ?? (parcel?.lastError != nil ? "ошибка запроса" : "ожидает статуса")) : "ожидает трек-номер",
                done: hasStatus
            )
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(hasStatus ? accent.opacity(0.45) : Color.clear, lineWidth: 1)
        )
    }

    private func cycleStep(icon: String, title: String, value: String, done: Bool, monoValue: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16))
                .foregroundColor(done ? accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.5)
                Text(value)
                    .font(.system(size: 12, weight: .medium, design: monoValue ? .monospaced : .default))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cycleArrow: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(.secondary.opacity(0.6))
            .padding(.top, 4)
            .padding(.horizontal, 4)
    }

    // MARK: Операции

    private func eventsSection(_ d: ParcelDetail, isLoading: Bool) -> some View {
        let events = d.events
        if events.isEmpty {
            return AnyView(
                Text("Операций по отправлению пока нет — в базе Почты России его ещё не сканировали. Как только появится первая операция, нажмите «Обновить».")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            )
        }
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

// MARK: - Лист «Добавить трек-номер к письму»

struct AddTrackSheet: View {
    let sender: Contact
    let recipient: Contact
    let label: HistoryEntry?
    let existingLetterID: String?
    let existingBarcode: String?
    let onAdded: (SentLetter) -> Void

    @EnvironmentObject var sent: SentLettersStore
    @EnvironmentObject var tracking: TrackingStore
    @Environment(\.dismiss) private var dismiss

    @State private var barcode = ""
    @State private var errorText = ""

    init(sender: Contact,
         recipient: Contact,
         label: HistoryEntry?,
         existingLetterID: String? = nil,
         existingBarcode: String? = nil,
         onAdded: @escaping (SentLetter) -> Void) {
        self.sender = sender
        self.recipient = recipient
        self.label = label
        self.existingLetterID = existingLetterID
        self.existingBarcode = existingBarcode
        self.onAdded = onAdded
        _barcode = State(initialValue: existingBarcode ?? "")
    }

    private var isAttaching: Bool { existingLetterID != nil }
    private var isEditing: Bool { existingBarcode?.isEmpty == false }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isEditing ? "Редактировать трек-номер"
                 : (isAttaching ? "Привязать трек-номер" : "Добавить трек-номер к письму"))
                .font(.system(size: 16, weight: .semibold))

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "envelope")
                    .font(.system(size: 16))
                    .foregroundColor(accent)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Кому: \(recipient.name)")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("От: \(sender.name)")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    if !recipient.index.isEmpty {
                        Text("Индекс получателя: \(recipient.index)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    if let l = label {
                        Text("Наклейка: \(l.action.title.lowercased()) \(TrackDate.format(l.date))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    } else {
                        Text("Записи о печати этой наклейки в истории нет — трек-номер всё равно можно привязать.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .controlBackgroundColor)))

            VStack(alignment: .leading, spacing: 5) {
                Text("ТРЕК-НОМЕР (РПО)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.6)
                TextField("14 цифр или RA123456789RU", text: $barcode)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .onSubmit { submit() }
                    .onChange(of: barcode) { _, _ in
                        if !errorText.isEmpty { errorText = "" }
                    }
                Text(isEditing
                     ? "Если указать другой номер, письмо начнёт отслеживаться по нему, а статус и операции будут запрошены заново."
                     : "Номер указан на квитанции Почты России. После привязки письмо появится в разделе «Отслеживание писем» и сразу начнёт отслеживаться.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !tracking.hasToken {
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(.orange)
                        Text("Токен API не задан: письмо сохранится, но статус не запросится, пока вы не укажете токен в разделе «Отслеживание писем».")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !errorText.isEmpty {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Отмена") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Сохранить" : (isAttaching ? "Привязать" : "Добавить")) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(barcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func submit() {
        guard let letter = sent.add(sender: sender, recipient: recipient, rawBarcode: barcode, label: label, updating: existingLetterID) else {
            errorText = sent.addError ?? "Не удалось добавить трек-номер."
            return
        }
        errorText = ""
        onAdded(letter)
        dismiss()
    }
}

// MARK: - Лист «Редактировать трек-номер»

/// Правка трек-номера у уже отслеживаемого отправления (письма или стороннего РПО).
/// `onSave` возвращает текст ошибки или nil при успехе.
struct EditTrackSheet: View {
    let currentBarcode: String
    let senderLine: String?
    let recipientLine: String?
    let onSave: (String) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var barcode: String
    @State private var errorText = ""
    @FocusState private var focused: Bool

    init(currentBarcode: String,
         senderLine: String? = nil,
         recipientLine: String? = nil,
         onSave: @escaping (String) -> String?) {
        self.currentBarcode = currentBarcode
        self.senderLine = senderLine
        self.recipientLine = recipientLine
        self.onSave = onSave
        _barcode = State(initialValue: currentBarcode)
    }

    private var trimmed: String {
        barcode.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Редактировать трек-номер")
                .font(.system(size: 16, weight: .semibold))

            if senderLine != nil || recipientLine != nil {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 15))
                        .foregroundColor(accent)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        if let r = recipientLine {
                            Text(r)
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        if let s = senderLine {
                            Text(s)
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .controlBackgroundColor)))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("ТРЕК-НОМЕР (РПО)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .kerning(0.6)
                TextField("14 цифр или RA123456789RU", text: $barcode)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($focused)
                    .onSubmit { submit() }
                    .onChange(of: barcode) { _, _ in
                        if !errorText.isEmpty { errorText = "" }
                    }
                Text("Если указать другой номер, статус и история операций будут запрошены заново по новому трек-номеру.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !errorText.isEmpty {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Отмена") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { focused = true }
    }

    private func submit() {
        guard !trimmed.isEmpty else { return }
        if let err = onSave(trimmed) {
            errorText = err
            return
        }
        errorText = ""
        dismiss()
    }
}
