import ScreenSnapCore
import Foundation

enum L10n {
    static let brand = "screen-snap"

    static let resourceBundle: Bundle = {
        let main = Bundle.main
        if main.path(forResource: "Localizable", ofType: "strings") != nil ||
            main.localizations.contains(where: {
                main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil,
                          forLocalization: $0) != nil
            }) {
            return main
        }
        return .module
    }()

    static let language: String = {
        let languages = resourceBundle.localizations.filter { $0 != "Base" }.sorted()
        let preferences = UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
        let preferred = Bundle.preferredLocalizations(from: languages, forPreferences: preferences).first
            ?? resourceBundle.developmentLocalization ?? "en"
        return preferred.lowercased() == "zh-hans" ? "zh-Hans" : preferred
    }()

    static let bundle = localizedBundle(for: language) ?? resourceBundle

    static func localizedBundle(for language: String) -> Bundle? {
        let directory = resourceBundle.localizations.first { $0.caseInsensitiveCompare(language) == .orderedSame }
            ?? language
        return resourceBundle.url(forResource: directory, withExtension: "lproj").flatMap(Bundle.init(url:))
    }

    static func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = bundle.localizedString(forKey: key, value: nil, table: nil)
        return args.isEmpty ? format : String(format: format, locale: Locale(identifier: language), arguments: args)
    }

    static func errorMessage(_ error: Error) -> String {
        if let composition = error as? ImageCompositionError {
            switch composition {
            case .invalidSelection: return tr("Select a valid capture area.")
            case .noIntersectingDisplay: return tr("The selection does not intersect a display.")
            case .imageTooLarge: return tr("The capture area is too large. Try a smaller selection.")
            case .cannotCreateImage: return tr("Could not create the screenshot. Try again.")
            }
        }
        if error is BeautifyComposer.RenderError {
            return tr("Could not render the beautified image.")
        }
        if error is ImageEncoder.EncodingError {
            return tr("Could not encode the screenshot in the selected format.")
        }
        return error.localizedDescription
    }
}
