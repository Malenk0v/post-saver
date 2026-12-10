import Foundation

/// The interface language chosen in Post Saver's tour (English unless the person picks another).
/// The app and the Safari extension share it through the app group, so messages follow it too.
enum Localized {
    static let languages = ["en", "ru"]
    static var language = "en"

    static var bundle: Bundle {
        Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    static func string(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }
}
