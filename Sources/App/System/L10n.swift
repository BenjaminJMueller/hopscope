import Foundation

/// Deutsche Texte stehen im Code, die englischen in
/// Localization/en.json. Die App folgt der Systemsprache.
enum L10n {
    static let isEnglish: Bool = {
        guard let first = Locale.preferredLanguages.first else { return false }
        return !first.hasPrefix("de")
    }()

    static let table: [String: String] = {
        guard isEnglish, let url = Bundle.main.url(forResource: "en", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return table
    }()
}

func tr(_ german: String) -> String { L10n.table[german] ?? german }
func tr(_ german: String, _ arguments: CVarArg...) -> String { String(format: tr(german), arguments: arguments) }
