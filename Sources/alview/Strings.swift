import Foundation

/// Whether alview speaks Turkish. macOS picks the language among those the app has;
/// the Turkish texts are in Resources/tr.lproj/Localizable.strings.
let isTurkish = Bundle.main.preferredLocalizations.first == "tr"
