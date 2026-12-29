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
}
