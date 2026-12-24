import Foundation

/// Every text of the window goes through here. It is English; another language would be joined in this one place.
func tr(_ text: String.LocalizationValue) -> String { String(localized: text) }
/// Dates and numbers of the window.
let english = Locale(identifier: "en")
/// The other side is translated: not when both speak the same language, and not when he has switched it off.
var translates: Bool { language.translated && Settings.shared.translates }
