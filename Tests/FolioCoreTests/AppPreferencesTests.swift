import Foundation
import Testing
@testable import FolioCore

@Suite struct AppPreferencesTests {

    @Test func testViewModeDefaultAndLegacyMigration() {
        #expect(AppPreferences.ViewMode.fromStoredValue(nil) == .read)
        #expect(AppPreferences.ViewMode.fromStoredValue("visual") == .edit)
        #expect(AppPreferences.ViewMode.fromStoredValue("design") == .design)
        #expect(AppPreferences.ViewMode.fromStoredValue("unknown_value") == .read)
    }

    @Test func testViewModeEditableWebViewFlag() {
        #expect(AppPreferences.ViewMode.read.isEditableWebView == false)
        #expect(AppPreferences.ViewMode.source.isEditableWebView == false)
        #expect(AppPreferences.ViewMode.edit.isEditableWebView == true)
        #expect(AppPreferences.ViewMode.design.isEditableWebView == true)
        #expect(AppPreferences.ViewMode.split.isEditableWebView == true)
    }

    @Test func testWindowOpenModeDefaultAndPersistence() {
        let key = "Folio_WindowOpenMode"
        let saved = UserDefaults.standard.string(forKey: key)
        defer {
            if let saved {
                UserDefaults.standard.set(saved, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        UserDefaults.standard.removeObject(forKey: key)
        #expect(AppPreferences.shared.windowOpenMode == .hybrid)

        AppPreferences.shared.windowOpenMode = .tabbedSingleWindow
        #expect(AppPreferences.shared.windowOpenMode == .tabbedSingleWindow)
        #expect(UserDefaults.standard.string(forKey: key) == "tabbed")

        AppPreferences.shared.windowOpenMode = .separateWindows
        #expect(AppPreferences.shared.windowOpenMode == .separateWindows)
        #expect(UserDefaults.standard.string(forKey: key) == "separate")

        UserDefaults.standard.set("non_existent_mode", forKey: key)
        #expect(AppPreferences.shared.windowOpenMode == .hybrid)
    }

    @Test func testShowDesignOverlayDefaultAndPersistence() {
        let key = "Folio_ShowDesignOverlay"
        let hadPreviousValue = UserDefaults.standard.object(forKey: key) != nil
        let saved = UserDefaults.standard.bool(forKey: key)
        defer {
            if hadPreviousValue {
                UserDefaults.standard.set(saved, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        UserDefaults.standard.removeObject(forKey: key)
        #expect(AppPreferences.shared.showDesignOverlay == false)

        AppPreferences.shared.showDesignOverlay = true
        #expect(AppPreferences.shared.showDesignOverlay == true)
        #expect(UserDefaults.standard.bool(forKey: key) == true)

        AppPreferences.shared.showDesignOverlay = false
        #expect(AppPreferences.shared.showDesignOverlay == false)
        #expect(UserDefaults.standard.bool(forKey: key) == false)
    }
}
