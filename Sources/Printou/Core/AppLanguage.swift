import Foundation

enum AppLanguage: String {
    case system, english = "en", portuguese = "pt-BR"

    // Freeze the running language. Editing AppleLanguages affects only the next launch.
    static let current = AppLanguage.system.resolve(Bundle.main.preferredLocalizations)

    func resolve(_ preferences: [String]) -> AppLanguage {
        guard self == .system else { return self }
        let supported = [Self.english.rawValue, Self.portuguese.rawValue]
        let preferred = Bundle.preferredLocalizations(from: supported, forPreferences: preferences)
        return preferred.first == Self.portuguese.rawValue ? .portuguese : .english
    }

    // Reading the merged defaults would mistake the global AppleLanguages for an override.
    static func saved(in defaults: UserDefaults, domain: String) -> AppLanguage {
        let languages = defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String]
        return languages?.first.flatMap(AppLanguage.init(rawValue:)) ?? .system
    }

    func save(in defaults: UserDefaults) {
        if self == .system {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([rawValue], forKey: "AppleLanguages")
        }
    }

    var requiresRelaunch: Bool {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let languages = global?["AppleLanguages"] as? [String] ?? []
        return resolve(languages) != Self.current
    }
}
