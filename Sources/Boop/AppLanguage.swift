import Foundation

enum AppLanguage {
    static let didChange = Notification.Name("AckMailAppLanguageDidChange")
    // Only expose languages with a complete app catalog; partial catalogs create
    // the mixed-language UI users reported. Add a locale here once fully translated.
    static let supported = ["en", "es", "de", "hi"]

    static func resolved(_ selection: String) -> String {
        if selection == "system" {
            let preferred = Bundle.preferredLocalizations(from: supported).first ?? "en"
            return supported.contains(preferred) ? preferred : "en"
        }
        return supported.contains(selection) ? selection : "en"
    }

    static func locale(for selection: String) -> Locale {
        selection == "system" ? .autoupdatingCurrent : Locale(identifier: resolved(selection))
    }

    static func format(_ key: String, _ values: CVarArg...) -> String {
        String(format: text(key), locale: locale(for: UserDefaults.standard.string(forKey: "ackmail.appLanguage") ?? "system"), arguments: values)
    }

    static func text(_ key: String) -> String {
        let selected = UserDefaults.standard.string(forKey: "ackmail.appLanguage") ?? "system"
        let language = resolved(selected)
        guard language != "en",
              let path = Bundle.main.path(forResource: language, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
}
