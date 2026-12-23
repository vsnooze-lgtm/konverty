import SwiftUI
import AppKit

/// Выпадающий выбор контакта с полем поиска по списку.
struct ContactPickerField: View {
    let items: [Contact]
    @Binding var selection: String?
    let helpText: String

    @State private var isPresented = false

    private var shownContact: Contact? {
        items.first { $0.id == selection } ?? items.first
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(shownContact?.pickerLabel ?? "Выберите из списка")
                    .font(.system(size: 13))
                    .foregroundColor(shownContact == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(Text(shownContact?.pickerLabel ?? "Выберите из списка"))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            ContactPickerPopover(
                items: items,
                selectedID: shownContact?.id
            ) { id in
                selection = id
            }
        }
    }
}

/// Содержимое поповера: поиск и отфильтрованный список контактов.
private struct ContactPickerPopover: View {
    let items: [Contact]
    let selectedID: String?
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hoveredID: String?
    @FocusState private var searchFocused: Bool

    private static let rowHeight: CGFloat = 44
    private static let maxListHeight: CGFloat = 300

    private var filtered: [Contact] {
        let tokens = query
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return items }
        return items.filter { contact in
            let haystack = [
                contact.name,
                contact.index,
                contact.city,
                contact.street,
                contact.unit,
            ]
            .joined(separator: " ")
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private var listHeight: CGFloat {
        guard !filtered.isEmpty else { return 68 }
        return min(CGFloat(filtered.count) * Self.rowHeight, Self.maxListHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
                TextField("Поиск по имени, индексу или адресу", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($searchFocused)
                    .onSubmit { chooseFirstMatch() }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Очистить поиск")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)

            Divider()

            if filtered.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary.opacity(0.7))
                    Text("Ничего не найдено")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: listHeight)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { contact in
                            contactRow(contact)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .frame(height: listHeight)
            }
        }
        .frame(width: 380)
        .onAppear {
            query = ""
            hoveredID = nil
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private func contactRow(_ contact: Contact) -> some View {
        let address = contact.address.replacingOccurrences(of: "\n", with: ", ")
        let isSelected = contact.id == selectedID
        let isHovered = contact.id == hoveredID
        return Button {
            choose(contact)
        } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.name)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !address.isEmpty || !contact.index.isEmpty {
                        Text(address.isEmpty ? contact.index : "\(contact.index) · \(address)")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(accent)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovered
                          ? accent.opacity(0.14)
                          : (isSelected ? accent.opacity(0.08) : Color.clear))
                    .padding(.horizontal, 4)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hoveredID = contact.id
            } else if hoveredID == contact.id {
                hoveredID = nil
            }
        }
    }

    private func chooseFirstMatch() {
        guard let first = filtered.first else { return }
        choose(first)
    }

    private func choose(_ contact: Contact) {
        onSelect(contact.id)
        dismiss()
    }
}
