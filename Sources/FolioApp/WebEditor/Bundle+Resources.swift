import Foundation

public extension Bundle {
    /// Resolves the resource bundle whether running from `swift run` or inside a packaged `.app`.
    static var folioResources: Bundle {
        if let resourceURL = Bundle.main.resourceURL {
            let directBundleURL = resourceURL.appendingPathComponent("Folio_FolioApp.bundle")
            if let directBundle = Bundle(url: directBundleURL) {
                return directBundle
            }
        }
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }

    /// Loads text content of a named resource from the resource bundle.
    static func loadResourceText(named name: String, withExtension ext: String) -> String? {
        let bundle = Bundle.folioResources
        guard let url = bundle.url(forResource: name, withExtension: ext) else {
            // Fallback: check main bundle directly
            if let mainURL = Bundle.main.url(forResource: name, withExtension: ext) {
                return try? String(contentsOf: mainURL, encoding: .utf8)
            }
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
