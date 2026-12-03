import Foundation

/// Inline bilingual copy, following the system language (Chinese if the first preferred
/// language is zh-*, else English). No .strings bundle: the .app is assembled by hand.
let isZh = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
func L(_ zh: String, _ en: String) -> String { isZh ? zh : en }
