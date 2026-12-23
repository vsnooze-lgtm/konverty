import Foundation

/// Определение города по почтовому индексу.
/// Основной источник — OpenStreetMap Nominatim (бесплатно, без ключа, JSON),
/// запасной — Zippopotam.us. Результаты кешируются в Application Support.
enum CityLookup {
    private static let lock = NSLock()
    private static var memoryCache: [String: String] = [:]
    private static var cacheLoaded = false

    private static var cacheURL: URL {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("Konverty", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("postcode_cache.json")
    }

    // MARK: - Кеш

    private static func loadCacheIfNeeded() {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        if let data = try? Data(contentsOf: cacheURL),
           let dict = try? JSONDecoder().decode([String: String].self, from: data) {
            memoryCache = dict
        }
    }

    private static func cachedCity(_ index: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        loadCacheIfNeeded()
        return memoryCache[index]
    }

    private static func store(_ index: String, _ city: String) {
        lock.lock(); defer { lock.unlock() }
        loadCacheIfNeeded()
        memoryCache[index] = city
        if let data = try? JSONEncoder().encode(memoryCache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    // MARK: - Публичный API

    /// Асинхронно возвращает строку вида «г. Подольск, Московская область» или nil.
    static func city(for index: String) async -> String? {
        let idx = index.filter { $0.isNumber }
        guard idx.count == 6 else { return nil }
        if let cached = cachedCity(idx) { return cached }
        if let result = await nominatim(idx) {
            store(idx, result)
            return result
        }
        if let result = await zippopotam(idx) {
            store(idx, result)
            return result
        }
        return nil
    }

    /// Синхронный вариант для CLI-проверки (--lookup-city).
    static func citySync(for index: String) -> String? {
        let idx = index.filter { $0.isNumber }
        guard idx.count == 6 else { return nil }
        if let cached = cachedCity(idx) { return cached }
        let sem = DispatchSemaphore(value: 0)
        var result: String?
        Task {
            result = await city(for: idx)
            sem.signal()
        }
        sem.wait()
        return result
    }

    // MARK: - Nominatim (OpenStreetMap)

    private static func nominatim(_ index: String) async -> String? {
        var comp = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        comp.queryItems = [
            URLQueryItem(name: "postalcode", value: index),
            URLQueryItem(name: "country", value: "Russia"),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "addressdetails", value: "1"),
            URLQueryItem(name: "limit", value: "1"),
            URLQueryItem(name: "accept-language", value: "ru"),
        ]
        guard let url = comp.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Konverty/1.1 (macOS app; local address-label printer)", forHTTPHeaderField: "User-Agent")
        req.setValue("ru", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = rows.first,
              let addr = first["address"] as? [String: Any] else { return nil }
        let keys = ["city", "town", "village", "municipality", "hamlet"]
        guard let city = keys.compactMap({ addr[$0] as? String }).first(where: { !$0.isEmpty }) else {
            return nil
        }
        let region = (addr["state"] as? String) ?? ""
        return format(city: city, region: region)
    }

    // MARK: - Zippopotam.us (запасной)

    private static func zippopotam(_ index: String) async -> String? {
        guard let url = URL(string: "https://api.zippopotam.us/ru/\(index)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("Konverty/1.1 (macOS app)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let places = obj["places"] as? [[String: Any]],
              let first = places.first,
              var name = first["place name"] as? String, !name.isEmpty else { return nil }
        // «Подольск 5» → «Подольск»
        name = name.replacingOccurrences(of: #"\s+\d+$"#, with: "", options: .regularExpression)
        let region = (first["state"] as? String) ?? ""
        return format(city: name, region: region)
    }

    // MARK: - Форматирование

    static func format(city rawCity: String, region rawRegion: String) -> String {
        let raw = rawCity.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        let prefixes = ["г.", "г ", "пгт", "пос.", "пос ", "посёлок", "поселок", "дер.", "с.", "ст-ца", "станица"]
        let hasPrefix = prefixes.contains { lower.hasPrefix($0) }
        let city = hasPrefix ? raw : "г. " + raw

        var region = rawRegion.trimmingCharacters(in: .whitespacesAndNewlines)
        region = region
            .replacingOccurrences(of: " Область", with: " область")
            .replacingOccurrences(of: " Край", with: " край")
            .replacingOccurrences(of: " Республика", with: " республика")
            .replacingOccurrences(of: " Автономный Округ", with: " автономный округ")

        if region.isEmpty || region.caseInsensitiveCompare(raw) == .orderedSame {
            return city
        }
        return "\(city), \(region)"
    }
}
