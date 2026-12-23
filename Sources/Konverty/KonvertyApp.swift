import SwiftUI
import PDFKit
import AppKit

@main
struct KonvertyApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var tracking = TrackingStore()
    @StateObject private var sent = SentLettersStore()

    init() {
        // Служебный режим: Konverty --lookup-city <индекс> — проверить определение города.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--lookup-city"), i + 1 < args.count {
            let idx = args[i + 1]
            if let city = CityLookup.citySync(for: idx) {
                print(city)
                exit(0)
            }
            print("Город не найден для индекса \(idx)")
            exit(1)
        }
        // Служебные режимы переноса данных:
        //   Konverty --export-data <file.json>
        //   Konverty --import-data <file.json>
        if let i = args.firstIndex(of: "--export-data"), i + 1 < args.count {
            let out = URL(fileURLWithPath: args[i + 1])
            let m = AppModel()
            do {
                let data = try m.backupData()
                try data.write(to: out, options: .atomic)
                print("Экспортировано: отправителей \(m.senders.count), получателей \(m.recipients.count), история \(m.history.count) → \(out.path)")
                exit(0)
            } catch {
                print("Ошибка экспорта: \(error.localizedDescription)")
                exit(1)
            }
        }
        if let i = args.firstIndex(of: "--import-data"), i + 1 < args.count {
            let src = URL(fileURLWithPath: args[i + 1])
            let m = AppModel()
            do {
                let summary = try m.importBackup(from: src)
                print(summary.message)
                exit(0)
            } catch {
                print("Ошибка импорта: \(error.localizedDescription)")
                exit(1)
            }
        }
        // Служебный режим трекинга: Konverty --track <трек-номер>
        // Токен берётся из переменной окружения POCHTA_TOKEN или из настроек приложения.
        if let i = args.firstIndex(of: "--track"), i + 1 < args.count {
            let code = PochtaTrackingClient.normalize(args[i + 1])
            if let err = PochtaTrackingClient.validate(code) {
                print("Ошибка: \(err)")
                exit(2)
            }
            let token = ProcessInfo.processInfo.environment["POCHTA_TOKEN"] ?? TrackingStorage.loadToken() ?? ""
            if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                print("Нет токена: задайте POCHTA_TOKEN или сохраните токен в приложении.")
                exit(2)
            }
            let sem = DispatchSemaphore(value: 0)
            var exitCode: Int32 = 0
            Task.detached {
                do {
                    let detail = try await PochtaTrackingClient(token: token).fetch(barcode: code)
                    print("barcode: \(detail.barcode)")
                    print("sender: \(detail.sender) | recipient: \(detail.recipient) | indexTo: \(detail.indexTo) | weight: \(detail.weight.map(String.init) ?? "-")")
                    print("type: \(detail.mailTypeText) / \(detail.mailCtgText) / \(detail.mailRankText)")
                    if let cur = detail.current {
                        print("status: \(cur.title) [\(cur.code)] \(TrackDate.format(cur.date))")
                    }
                    let events = detail.events
                    print("events: \(events.count)")
                    for e in events {
                        let place = [e.city, e.index, e.description].filter { !$0.isEmpty }.joined(separator: " · ")
                        print("  \(TrackDate.format(e.date))  \(e.humanStatus)  \(place)")
                    }
                } catch {
                    print("Ошибка: \(error.localizedDescription)")
                    exitCode = 1
                }
                sem.signal()
            }
            sem.wait()
            exit(exitCode)
        }
        // Служебный режим разбора сохранённого ответа API: Konverty --track-parse <file.json> [<трек-номер>]
        if let i = args.firstIndex(of: "--track-parse"), i + 1 < args.count {
            let url = URL(fileURLWithPath: args[i + 1])
            let barcode = i + 2 < args.count ? PochtaTrackingClient.normalize(args[i + 2]) : ""
            guard let data = try? Data(contentsOf: url) else {
                print("Не удалось прочитать файл: \(url.path)")
                exit(1)
            }
            do {
                let detail = try TrackParser.parse(data: data, barcode: barcode)
                print("barcode: \(detail.barcode)")
                print("sender: \(detail.sender) | recipient: \(detail.recipient) | indexTo: \(detail.indexTo) | weight: \(detail.weight.map(String.init) ?? "-")")
                print("type: \(detail.mailTypeText) / \(detail.mailCtgText) / \(detail.mailRankText)")
                if let cur = detail.current {
                    print("status: \(cur.title) [\(cur.code)] \(TrackDate.format(cur.date))")
                }
                let events = detail.events
                print("events: \(events.count)")
                for e in events {
                    let place = [e.city, e.index, e.description].filter { !$0.isEmpty }.joined(separator: " · ")
                    print("  \(TrackDate.format(e.date))  \(e.humanStatus)  \(place)")
                }
                exit(0)
            } catch {
                print("Ошибка разбора: \(error.localizedDescription)")
                exit(1)
            }
        }
        // Служебный режим для проверки вёрстки без UI: Konverty --export-pdf <файл.pdf> [<contacts.json>]
        if let i = args.firstIndex(of: "--export-pdf"), i + 1 < args.count {
            let out = args[i + 1]
            var store: StoreFile?
            let fm = FileManager.default
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("KonvertyTracking/contacts.json")
            let candidates: [String] = [i + 2 < args.count ? args[i + 2] : support.path]
            for path in candidates {
                if let d = try? Data(contentsOf: URL(fileURLWithPath: path)),
                   let s = try? JSONDecoder().decode(StoreFile.self, from: d) {
                    store = s
                    break
                }
            }
            let sender = store?.senders.first ?? Contact(name: "Петров Пётр Петрович",
                                                         index: "101000",
                                                         address: "ул. Примерная, д.1, кв. 1\nг. Москва")
            let recipient = store?.recipients.first ?? Contact(name: "Иванова Анна Сергеевна",
                                                               index: "190000",
                                                               address: "ул. Тестовая, д.2\nг. Санкт-Петербург")
            if let data = Layout.renderPDF(sender: sender, recipient: recipient) {
                try? data.write(to: URL(fileURLWithPath: out))
                print("PDF записан: \(out) (\(data.count) байт)")
                exit(0)
            }
            print("Не удалось сформировать PDF")
            exit(1)
        }
    }

    var body: some Scene {
        WindowGroup("Конверты+") {
            ContentView()
                .environmentObject(model)
                .environmentObject(tracking)
                .environmentObject(sent)
                .frame(minWidth: 1080, minHeight: 700)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Новый отправитель") { model.beginAdd(kind: .sender) }
                    .keyboardShortcut("n", modifiers: [.command])
                Button("Новый получатель") { model.beginAdd(kind: .recipient) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .printItem) {
                Button("Печать…") { model.printLabel() }
                    .keyboardShortcut("p", modifiers: [.command])
                    .disabled(model.pdfData == nil)
                Button("Сохранить PDF…") { model.savePDF() }
                    .keyboardShortcut("s", modifiers: [.command])
                    .disabled(model.pdfData == nil)
            }
            CommandGroup(replacing: .importExport) {
                Button("Экспортировать контакты и историю…") { model.exportBackup() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                Button("Импортировать контакты и историю…") { model.importBackup() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
    }
}
