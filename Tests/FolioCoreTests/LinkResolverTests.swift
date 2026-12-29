import Foundation
import Testing
@testable import FolioCore

@Suite struct LinkResolverTests {

    @Test func testFileURLWithPercentEncodedChineseMarkdown() {
        let input = "file:///Users/kai/Downloads/go_project/%E7%AE%80%E5%8E%86%E9%A1%B9%E7%9B%AE/codingJudge/docs/README.md"
        let resolved = LinkResolver.resolve(href: input, documentURL: nil)
        guard case .localFile(let url) = resolved else {
            Issue.record("Expected .localFile, got \(resolved)")
            return
        }
        #expect(url.path == "/Users/kai/Downloads/go_project/简历项目/codingJudge/docs/README.md")
    }

    @Test func testFileURLWithUnencodedChineseAndSpacesAndFragment() {
        let input = "file:///Users/kai/Downloads/测试 目录/笔记.md#第1节"
        let resolved = LinkResolver.resolve(href: input, documentURL: nil)
        guard case .localFile(let url) = resolved else {
            Issue.record("Expected .localFile, got \(resolved)")
            return
        }
        #expect(url.path == "/Users/kai/Downloads/测试 目录/笔记.md")
    }

    @Test func testRelativeMarkdownAndParentDirectoryLinks() {
        let documentURL = URL(fileURLWithPath: "/Users/kai/Downloads/roadmap/index.html")

        let rel1 = "./docs/01-Go基础.md#intro"
        let res1 = LinkResolver.resolve(href: rel1, documentURL: documentURL)
        guard case .localFile(let url1) = res1 else {
            Issue.record("Expected .localFile, got \(res1)")
            return
        }
        #expect(url1.path == "/Users/kai/Downloads/roadmap/docs/01-Go基础.md")

        let rel2 = "../notes/%E9%9D%A2%E8%AF%95.md"
        let res2 = LinkResolver.resolve(href: rel2, documentURL: documentURL)
        guard case .localFile(let url2) = res2 else {
            Issue.record("Expected .localFile, got \(res2)")
            return
        }
        #expect(url2.path == "/Users/kai/Downloads/notes/面试.md")
    }

    @Test func testFolioDocSchemeRelativeLinkAndAnchor() {
        let documentURL = URL(fileURLWithPath: "/Users/kai/Downloads/roadmap/index.html")

        let link1 = "folio-doc://document/docs/README.md"
        let res1 = LinkResolver.resolve(href: link1, documentURL: documentURL)
        guard case .localFile(let url1) = res1 else {
            Issue.record("Expected .localFile, got \(res1)")
            return
        }
        #expect(url1.path == "/Users/kai/Downloads/roadmap/docs/README.md")

        let link2 = "folio-doc://document/index.html#overview"
        let res2 = LinkResolver.resolve(href: link2, documentURL: documentURL)
        #expect(res2 == .inPageAnchor("overview"))
    }

    @Test func testInPageAnchorExternalAndSecuritySchemes() {
        #expect(LinkResolver.resolve(href: "#overview", documentURL: nil) == .inPageAnchor("overview"))
        #expect(LinkResolver.resolve(href: "https://example.com/a?b=1", documentURL: nil) == .externalURL(URL(string: "https://example.com/a?b=1")!))
        #expect(LinkResolver.resolve(href: "mailto:test@example.com", documentURL: nil) == .externalURL(URL(string: "mailto:test@example.com")!))
        #expect(LinkResolver.resolve(href: "javascript:alert(1)", documentURL: nil) == .invalid)
        #expect(LinkResolver.resolve(href: "", documentURL: nil) == .invalid)

        // 未保存文档（documentURL: nil）下相对路径 "README.md" -> .invalid
        #expect(LinkResolver.resolve(href: "README.md", documentURL: nil) == .invalid)

        // 但 "file:///tmp/a.md" 仍返回 .localFile
        let fileRes = LinkResolver.resolve(href: "file:///tmp/a.md", documentURL: nil)
        guard case .localFile(let fileURL) = fileRes else {
            Issue.record("Expected .localFile, got \(fileRes)")
            return
        }
        #expect(fileURL.path == "/tmp/a.md")
    }
}
