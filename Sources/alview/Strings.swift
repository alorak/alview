import Foundation

/// Turkish on a Turkish system, English everywhere else.
let isTurkish = Locale.preferredLanguages.first?.hasPrefix("tr") ?? false

func L(_ turkish: String, _ english: String) -> String { isTurkish ? turkish : english }
