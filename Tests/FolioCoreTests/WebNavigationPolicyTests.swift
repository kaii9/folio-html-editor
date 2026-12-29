import Foundation
import Testing
@testable import FolioCore

@Suite struct WebNavigationPolicyTests {

    @Test func testEmbeddedIframeVideoLoadsInWebViewWithoutOpeningBrowser() {
        let bilibiliURL = URL(string: "https://player.bilibili.com/player.html?isOutside=true&bvid=BV13ctf6RECM")!
        #expect(WebNavigationPolicy.decide(url: bilibiliURL, isMainFrame: false, isLinkActivated: false) == .allowInWebView)

        let aboutBlankURL = URL(string: "about:blank")!
        #expect(WebNavigationPolicy.decide(url: aboutBlankURL, isMainFrame: false, isLinkActivated: false) == .allowInWebView)

        let bilibiliSchemeURL = URL(string: "bilibili://video/123")!
        #expect(WebNavigationPolicy.decide(url: bilibiliSchemeURL, isMainFrame: false, isLinkActivated: false) == .cancelSilently)
    }

    @Test func testMainFrameDocumentLoadAllowsFolioDocAndBlocksAutoExternalRedirect() {
        let docURL = URL(string: "folio-doc://document/index.html?rev=1")!
        #expect(WebNavigationPolicy.decide(url: docURL, isMainFrame: true, isLinkActivated: false) == .allowInWebView)

        let bilibiliPlayerURL = URL(string: "https://player.bilibili.com/player.html?isOutside=true&bvid=BV13ctf6RECM")!
        #expect(WebNavigationPolicy.decide(url: bilibiliPlayerURL, isMainFrame: true, isLinkActivated: false) == .cancelSilently)

        let httpURL = URL(string: "http://example.com")!
        #expect(WebNavigationPolicy.decide(url: httpURL, isMainFrame: true, isLinkActivated: false) == .cancelSilently)
    }

    @Test func testUserClickedMainFrameLinksOpenExternally() {
        let bilibiliWebURL = URL(string: "https://www.bilibili.com/video/BV13ctf6RECM/")!
        #expect(WebNavigationPolicy.decide(url: bilibiliWebURL, isMainFrame: true, isLinkActivated: true) == .openExternally)

        let fileURL = URL(string: "file:///Users/kai/a.md")!
        #expect(WebNavigationPolicy.decide(url: fileURL, isMainFrame: true, isLinkActivated: true) == .openExternally)

        let folioDocURL = URL(string: "folio-doc://document/readme.md")!
        #expect(WebNavigationPolicy.decide(url: folioDocURL, isMainFrame: true, isLinkActivated: true) == .openExternally)
    }

    @Test func testBlankTargetPopupRequiresExplicitUserClick() {
        let bilibiliWebURL = URL(string: "https://www.bilibili.com/video/BV13ctf6RECM/")!
        #expect(WebNavigationPolicy.decide(url: bilibiliWebURL, isMainFrame: nil, isLinkActivated: true) == .openExternally)

        let adsURL = URL(string: "https://ads.example.com")!
        #expect(WebNavigationPolicy.decide(url: adsURL, isMainFrame: nil, isLinkActivated: false) == .cancelSilently)

        let jsURL = URL(string: "javascript:alert(1)")!
        #expect(WebNavigationPolicy.decide(url: jsURL, isMainFrame: nil, isLinkActivated: true) == .cancelSilently)
    }

    @Test func testNilURLAllowsSafely() {
        #expect(WebNavigationPolicy.decide(url: nil, isMainFrame: true, isLinkActivated: false) == .allowInWebView)
        #expect(WebNavigationPolicy.decide(url: nil, isMainFrame: false, isLinkActivated: false) == .allowInWebView)
        #expect(WebNavigationPolicy.decide(url: nil, isMainFrame: nil, isLinkActivated: true) == .allowInWebView)
    }
}
