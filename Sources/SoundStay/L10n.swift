import Foundation

/// Inline bilingual copy. Language comes from Settings ("system" / "zh" / "en"); "system" follows
/// the first preferred language. Read on every call, so a switch shows up on the next redraw.
/// No .strings bundle: the .app is assembled by hand.
var isZh: Bool {
    switch UserDefaults.standard.string(forKey: "language") {
    case "zh": return true
    case "en": return false
    default: return Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
    }
}
func L(_ zh: String, _ en: String) -> String { isZh ? zh : en }
