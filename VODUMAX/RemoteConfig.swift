import Foundation
import SwiftUI

struct RemoteTabConfig: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let icon: String
    let labels: [String]
    let url: String?
    let isSearch: Bool?
}

struct RemoteExtraItem: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let icon: String
    let url: String
    let openExternally: Bool?
    let badge: String?
}

struct RemoteConfig: Codable, Equatable {
    var appName: String
    var latestVersion: String
    var minVersion: String
    var forceUpdate: Bool
    var updateTitle: String
    var updateMessage: String
    var updateURL: String
    var maintenanceMode: Bool
    var maintenanceTitle: String
    var maintenanceMessage: String
    var announcementEnabled: Bool
    var announcementText: String
    var announcementURL: String
    var primaryColor: String
    var accentColor: String
    var backgroundColor: String
    var homeURL: String
    var adBlockEnabled: Bool
    var autoNativePlayer: Bool
    var hideWebBottomBar: Bool
    var showBlockedCounter: Bool
    var extraBlockedDomains: [String]
    var customCSS: String
    var customJS: String
    var tabs: [RemoteTabConfig]
    var extraItems: [RemoteExtraItem]

    static let defaultConfig = RemoteConfig(
        appName: "VODU MAX",
        latestVersion: "2.0.0",
        minVersion: "1.0.0",
        forceUpdate: false,
        updateTitle: "تحديث جديد متاح",
        updateMessage: "يتوفر إصدار أحدث بمميزات وتحسينات جديدة وأداء أسرع.",
        updateURL: "https://github.com/NEXT11DEV/VODUMAX-iOS",
        maintenanceMode: false,
        maintenanceTitle: "صيانة مؤقتة",
        maintenanceMessage: "نعمل حالياً على تحسين السيرفرات، نعود قريباً.",
        announcementEnabled: false,
        announcementText: "",
        announcementURL: "",
        primaryColor: "#10B981",
        accentColor: "#34D399",
        backgroundColor: "#060E0A",
        homeURL: "https://vodu-max-4kq7.web.zaka.live/",
        adBlockEnabled: true,
        autoNativePlayer: true,
        hideWebBottomBar: true,
        showBlockedCounter: true,
        extraBlockedDomains: [],
        customCSS: "",
        customJS: "",
        tabs: [
            RemoteTabConfig(id: "home", title: "الرئيسية", icon: "house.fill", labels: ["الرئيسية", "Home"], url: "", isSearch: false),
            RemoteTabConfig(id: "movies", title: "أفلام", icon: "film.fill", labels: ["أفلام", "الأفلام", "Movies"], url: "", isSearch: false),
            RemoteTabConfig(id: "series", title: "مسلسلات", icon: "tv.fill", labels: ["مسلسلات", "المسلسلات", "Series"], url: "", isSearch: false),
            RemoteTabConfig(id: "library", title: "مكتبات", icon: "books.vertical.fill", labels: ["مكتبات", "المكتبات", "مكتبتي", "Library", "My List"], url: "", isSearch: false),
            RemoteTabConfig(id: "search", title: "بحث", icon: "magnifyingglass", labels: ["بحث", "ابحث", "Search"], url: "", isSearch: true)
        ],
        extraItems: []
    )
}

final class RemoteConfigManager: ObservableObject {
    static var remoteURLBase: String {
        let host = "raw.githubusercontent.com"
        return "https://" + host + "/NEXT11DEV/VODUMAX-iOS/main/config/remote_config.json"
    }
    private static let cacheKey = "vodumax.remote_config.cache.v2"

    @Published var config: RemoteConfig = RemoteConfig.defaultConfig
    @Published var lastUpdated: Date?
    @Published var isRefreshing: Bool = false

    init() {
        loadCached()
    }

    var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var needsUpdate: Bool {
        isVersion(config.latestVersion, newerThan: currentAppVersion)
    }

    var isForceUpdateRequired: Bool {
        (config.forceUpdate && needsUpdate) || isVersion(config.minVersion, newerThan: currentAppVersion)
    }

    private func loadCached() {
        guard let data = UserDefaults.standard.data(forKey: Self.cacheKey),
              let decoded = try? JSONDecoder().decode(RemoteConfig.self, from: data) else {
            return
        }
        self.config = decoded
    }

    func fetch(completion: ((Bool) -> Void)? = nil) {
        let stamp = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: "\(Self.remoteURLBase)?t=\(stamp)") else {
            completion?(false)
            return
        }

        DispatchQueue.main.async { self.isRefreshing = true }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshing = false

                guard error == nil,
                      let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let data = data,
                      let decoded = try? JSONDecoder().decode(RemoteConfig.self, from: data) else {
                    completion?(false)
                    return
                }

                self.config = decoded
                self.lastUpdated = Date()
                UserDefaults.standard.set(data, forKey: Self.cacheKey)
                completion?(true)
            }
        }.resume()
    }

    private func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let l = lhs.split(separator: ".").compactMap { Int($0) }
        let r = rhs.split(separator: ".").compactMap { Int($0) }
        let count = max(l.count, r.count)
        for i in 0..<count {
            let lv = i < l.count ? l[i] : 0
            let rv = i < r.count ? r[i] : 0
            if lv != rv { return lv > rv }
        }
        return false
    }
}

extension Color {
    init(hex: String, fallback: Color = Color(red: 0.063, green: 0.725, blue: 0.506)) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else {
            self = fallback
            return
        }
        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            self = fallback
            return
        }
        self = Color(red: r, green: g, blue: b)
    }
}
