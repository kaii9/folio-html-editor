import Foundation

public enum DocumentSecurityPolicy: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case isolated      // 禁止页面 JS + 禁止外部联网
    case scriptsOnly   // 允许本地脚本 + 禁止外部联网
    case trusted       // 允许脚本 + 允许外部联网（仍受 WKContentWorld 隔离保护）

    public var id: String { rawValue }

    public var allowsPageJavaScript: Bool {
        switch self {
        case .isolated: return false
        case .scriptsOnly, .trusted: return true
        }
    }

    public var allowsExternalNetwork: Bool {
        switch self {
        case .isolated, .scriptsOnly: return false
        case .trusted: return true
        }
    }

    public var title: String {
        switch self {
        case .isolated: return FolioL10n.text("安全隔离", "Isolated")
        case .scriptsOnly: return FolioL10n.text("仅放行本地脚本", "Scripts Only")
        case .trusted: return FolioL10n.text("信任此文件", "Trust Document")
        }
    }

    public var detailDescription: String {
        switch self {
        case .isolated: return FolioL10n.text("禁用页面脚本与外部联网，仅渲染本地安全内容", "Disable page scripts and external networking, only rendering safe local content")
        case .scriptsOnly: return FolioL10n.text("允许本地交互脚本（目录/图表），继续禁止所有外网请求", "Allow local interactive scripts (TOC/charts) while blocking all external network requests")
        case .trusted: return FolioL10n.text("放行页面脚本与外链图片/字体/视频，原生桥仍受隔离保护", "Allow page scripts and external images/fonts/media; native bridge remains isolated")
        }
    }

    public var symbolName: String {
        switch self {
        case .isolated: return "lock.shield.fill"
        case .scriptsOnly: return "shield.lefthalf.filled"
        case .trusted: return "checkmark.shield"
        }
    }

    /// 返回需注入 HTTP 响应头的 Content-Security-Policy；`.trusted` 返回 `nil`
    public func contentSecurityPolicyHeader() -> String? {
        switch self {
        case .isolated:
            return "default-src 'none'; img-src 'self' folio-doc: data: blob:; style-src 'self' folio-doc: 'unsafe-inline' data:; font-src 'self' folio-doc: data:; media-src 'self' folio-doc: data: blob:; script-src 'none'; connect-src 'none'; frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'self' folio-doc:;"
        case .scriptsOnly:
            return "default-src 'none'; img-src 'self' folio-doc: data: blob:; style-src 'self' folio-doc: 'unsafe-inline' data:; font-src 'self' folio-doc: data:; media-src 'self' folio-doc: data: blob:; script-src 'self' folio-doc: 'unsafe-inline' 'unsafe-eval' blob:; connect-src 'none'; frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'self' folio-doc:;"
        case .trusted:
            return nil
        }
    }

    /// 隔离或禁网模式下允许通过 `folio-doc:` 相对路径加载的安全静态子资源扩展名判断
    public static func isSafeRelativeAssetExtension(_ ext: String) -> Bool {
        var cleanExt = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanExt.hasPrefix(".") {
            cleanExt = String(cleanExt.dropFirst())
        }
        guard !cleanExt.isEmpty else { return false }
        let safeExtensions: Set<String> = [
            "png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp", "ico",
            "css", "js", "mjs",
            "woff", "woff2", "ttf", "otf",
            "mp4", "webm", "ogg", "mp3", "wav", "m4a"
        ]
        return safeExtensions.contains(cleanExt)
    }
}

public enum SecurityRiskSeverity: Int, Codable, Equatable, Comparable, Sendable {
    case low = 1
    case medium = 2
    case high = 3

    public static func < (lhs: SecurityRiskSeverity, rhs: SecurityRiskSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var displayTitle: String {
        switch self {
        case .low: return FolioL10n.text("低风险", "Low Risk")
        case .medium: return FolioL10n.text("中风险", "Medium Risk")
        case .high: return FolioL10n.text("高风险", "High Risk")
        }
    }
}

public enum SecurityFindingKind: String, CaseIterable, Codable, Equatable, Sendable {
    case bridgeAccessAttempt
    case externalScript
    case networkExfiltrationAPI
    case autoRedirectOrPopup
    case externalFormSubmission
    case externalIframeOrObject
    case dynamicCodeExecution
    case externalResource
    case inlineScriptOrHandler

    public var defaultSeverity: SecurityRiskSeverity {
        switch self {
        case .bridgeAccessAttempt, .externalScript, .networkExfiltrationAPI, .autoRedirectOrPopup:
            return .high
        case .externalFormSubmission, .externalIframeOrObject, .dynamicCodeExecution, .externalResource:
            return .medium
        case .inlineScriptOrHandler:
            return .low
        }
    }

    public var defaultTitle: String {
        switch self {
        case .bridgeAccessAttempt: return FolioL10n.text("原生应用桥探测", "Native Bridge Access Attempt")
        case .externalScript: return FolioL10n.text("外部远程脚本", "External Script")
        case .networkExfiltrationAPI: return FolioL10n.text("外发网络请求 API", "Network Request API")
        case .autoRedirectOrPopup: return FolioL10n.text("自动重定向或弹窗", "Automatic Redirect or Popup")
        case .externalFormSubmission: return FolioL10n.text("外部表单提交", "External Form Submission")
        case .externalIframeOrObject: return FolioL10n.text("外部嵌入框架或对象", "External Embedded Frame or Object")
        case .dynamicCodeExecution: return FolioL10n.text("动态代码执行", "Dynamic Code Execution")
        case .externalResource: return FolioL10n.text("外部静态网络资源", "External Static Resource")
        case .inlineScriptOrHandler: return FolioL10n.text("页面内嵌脚本或事件", "Inline Script or Event Handler")
        }
    }

    public var defaultDetail: String {
        switch self {
        case .bridgeAccessAttempt: return FolioL10n.text("页面脚本尝试访问原生宿主环境接口", "Page script attempted to access native host environment interfaces")
        case .externalScript: return FolioL10n.text("页面引用了外部网络脚本文件", "Page references external remote script files")
        case .networkExfiltrationAPI: return FolioL10n.text("脚本包含主动网络通信或数据外发调用", "Script contains active network communication or data exfiltration calls")
        case .autoRedirectOrPopup: return FolioL10n.text("页面包含自动跳转、弹窗打开或定时刷新指令", "Page contains automatic redirection, popup, or refresh directives")
        case .externalFormSubmission: return FolioL10n.text("表单 action 指向外部远程服务器", "Form action points to an external remote server")
        case .externalIframeOrObject: return FolioL10n.text("页面嵌入了外部 iframe 或媒体对象", "Page embeds external iframes or media objects")
        case .dynamicCodeExecution: return FolioL10n.text("脚本使用了 eval 或动态代码构造器", "Script uses eval or dynamic code constructors")
        case .externalResource: return FolioL10n.text("页面引用了外部图片、样式表、字体或多媒体资源", "Page references external images, stylesheets, fonts, or multimedia")
        case .inlineScriptOrHandler: return FolioL10n.text("页面包含本地脚本块或 HTML 内联事件监听器", "Page contains local script blocks or inline HTML event listeners")
        }
    }
}

public struct SecurityFinding: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: SecurityFindingKind
    public let severity: SecurityRiskSeverity
    public let title: String
    public let detail: String
    public let count: Int

    public init(id: String, kind: SecurityFindingKind, severity: SecurityRiskSeverity, title: String, detail: String, count: Int) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.title = title
        self.detail = detail
        self.count = count
    }
}

public struct HTMLSecurityReport: Codable, Equatable, Sendable {
    public let findings: [SecurityFinding]
    public let externalDomains: [String]
    public let highestSeverity: SecurityRiskSeverity?

    public var isClean: Bool { findings.isEmpty }

    /// 只要检出任意风险项（高/中/低），首次打开时均需提示确认（纯静态无风险文档不弹窗）
    public var requiresUserPrompt: Bool { !findings.isEmpty }

    public var summaryTitle: String {
        guard let highest = highestSeverity else {
            return FolioL10n.text("未发现安全风险", "No security risks detected")
        }
        switch highest {
        case .high: return FolioL10n.text("检测到高风险活动内容", "High-risk active content detected")
        case .medium: return FolioL10n.text("检测到外部联网或嵌入内容", "External network or embedded content detected")
        case .low: return FolioL10n.text("检测到页面内嵌脚本", "Inline script detected")
        }
    }

    public init(findings: [SecurityFinding], externalDomains: [String]) {
        self.findings = findings
        self.externalDomains = externalDomains
        self.highestSeverity = findings.map(\.severity).max()
    }
}

public enum HTMLSecurityScanner {
    public static func scan(html: String) -> HTMLSecurityReport {
        // 第一步去注释：先移除 HTML 注释 <!--[\s\S]*?-->，避免被注释掉的 <script> 或外链误报
        let decommented = html.replacingOccurrences(
            of: #"<!--[\s\S]*?-->"#,
            with: "",
            options: .regularExpression
        )

        var externalDomains = Set<String>()
        var counts: [SecurityFindingKind: Int] = [:]

        func increment(_ kind: SecurityFindingKind, by amount: Int = 1) {
            counts[kind, default: 0] += amount
        }

        var scriptBodiesToScan: [String] = []

        // 第二步提取 <script> 块内容与属性
        let scriptTagRegex = try? NSRegularExpression(
            pattern: #"(?i)<script\b([^>]*)(?:>([\s\S]*?)<\/script\s*>|\/>)"#,
            options: []
        )
        let scriptTypeRegex = try? NSRegularExpression(
            pattern: #"(?i)\btype\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#,
            options: []
        )
        let scriptSrcRegex = try? NSRegularExpression(
            pattern: #"(?i)\bsrc\s*=\s*(?:"\s*([^"'\s>]+)\s*"|'\s*([^"'\s>]+)\s*'|([^\s>]+))"#,
            options: []
        )

        if let scriptTagRegex {
            let nsString = decommented as NSString
            let matches = scriptTagRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                let attrsRange = match.range(at: 1)
                let attrs = attrsRange.location != NSNotFound ? nsString.substring(with: attrsRange) : ""
                let bodyRange = match.numberOfRanges > 2 ? match.range(at: 2) : NSRange(location: NSNotFound, length: 0)
                let body = bodyRange.location != NSNotFound ? nsString.substring(with: bodyRange) : ""

                // 忽略纯数据脚本类型：application/json、application/ld+json、text/template 等
                if let scriptTypeRegex {
                    let attrsNSString = attrs as NSString
                    let typeMatches = scriptTypeRegex.matches(in: attrs, options: [], range: NSRange(location: 0, length: attrsNSString.length))
                    if let firstTypeMatch = typeMatches.first {
                        let typeVal: String
                        if firstTypeMatch.range(at: 1).location != NSNotFound {
                            typeVal = attrsNSString.substring(with: firstTypeMatch.range(at: 1))
                        } else if firstTypeMatch.range(at: 2).location != NSNotFound {
                            typeVal = attrsNSString.substring(with: firstTypeMatch.range(at: 2))
                        } else if firstTypeMatch.range(at: 3).location != NSNotFound {
                            typeVal = attrsNSString.substring(with: firstTypeMatch.range(at: 3))
                        } else {
                            typeVal = ""
                        }
                        if isDataScriptType(typeVal) {
                            continue
                        }
                    }
                }

                // 检查外部远程脚本 src
                if let scriptSrcRegex {
                    let attrsNSString = attrs as NSString
                    let srcMatches = scriptSrcRegex.matches(in: attrs, options: [], range: NSRange(location: 0, length: attrsNSString.length))
                    if let firstSrcMatch = srcMatches.first {
                        let srcVal: String
                        if firstSrcMatch.range(at: 1).location != NSNotFound {
                            srcVal = attrsNSString.substring(with: firstSrcMatch.range(at: 1))
                        } else if firstSrcMatch.range(at: 2).location != NSNotFound {
                            srcVal = attrsNSString.substring(with: firstSrcMatch.range(at: 2))
                        } else if firstSrcMatch.range(at: 3).location != NSNotFound {
                            srcVal = attrsNSString.substring(with: firstSrcMatch.range(at: 3))
                        } else {
                            srcVal = ""
                        }
                        let trimmedSrc = srcVal.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmedSrc.hasPrefix("http://") || trimmedSrc.hasPrefix("https://") || trimmedSrc.hasPrefix("//") {
                            increment(.externalScript)
                            if let domain = extractDomain(from: trimmedSrc) {
                                externalDomains.insert(domain)
                            }
                        }
                    }
                }

                // 检查非空内联体
                let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedBody.isEmpty {
                    increment(.inlineScriptOrHandler)
                    scriptBodiesToScan.append(trimmedBody)
                }
            }
        }

        // 内联事件处理器与 javascript: href
        let eventHandlerRegex = try? NSRegularExpression(
            pattern: #"(?i)\b(on(?:error|load|click|mouseover|focus|submit|input|change|animationstart))\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#,
            options: []
        )
        if let eventHandlerRegex {
            let nsString = decommented as NSString
            let matches = eventHandlerRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                increment(.inlineScriptOrHandler)
                var handlerCode = ""
                if match.range(at: 2).location != NSNotFound {
                    handlerCode = nsString.substring(with: match.range(at: 2))
                } else if match.range(at: 3).location != NSNotFound {
                    handlerCode = nsString.substring(with: match.range(at: 3))
                } else if match.range(at: 4).location != NSNotFound {
                    handlerCode = nsString.substring(with: match.range(at: 4))
                }
                if !handlerCode.isEmpty {
                    scriptBodiesToScan.append(handlerCode)
                }
            }
        }

        let jsHrefRegex = try? NSRegularExpression(
            pattern: #"(?i)\bhref\s*=\s*(?:"\s*javascript:([^"]*)"|'\s*javascript:([^']*)'|javascript:([^\s>]+))"#,
            options: []
        )
        if let jsHrefRegex {
            let nsString = decommented as NSString
            let matches = jsHrefRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                increment(.inlineScriptOrHandler)
                var handlerCode = ""
                if match.range(at: 1).location != NSNotFound {
                    handlerCode = nsString.substring(with: match.range(at: 1))
                } else if match.range(at: 2).location != NSNotFound {
                    handlerCode = nsString.substring(with: match.range(at: 2))
                } else if match.range(at: 3).location != NSNotFound {
                    handlerCode = nsString.substring(with: match.range(at: 3))
                }
                if !handlerCode.isEmpty {
                    scriptBodiesToScan.append(handlerCode)
                }
            }
        }

        // 在可执行脚本体内与事件处理器内扫描高/中风险特征
        for code in scriptBodiesToScan {
            let bridgeMatches = countMatches(pattern: #"\bfolioBridge\b|\bwebkit\.messageHandlers\b|\b__folioAPI\b"#, in: code)
            if bridgeMatches > 0 {
                increment(.bridgeAccessAttempt, by: bridgeMatches)
            }

            let networkMatches = countMatches(pattern: #"\bfetch\s*\(|\bXMLHttpRequest\b|\bsendBeacon\s*\(|\bnew\s+WebSocket\s*\(|\bnew\s+EventSource\s*\("#, in: code)
            if networkMatches > 0 {
                increment(.networkExfiltrationAPI, by: networkMatches)
            }

            let redirectMatches = countMatches(pattern: #"\bwindow\.location\b|\bdocument\.location\b|\blocation\.href\s*=|\blocation\.replace\s*\(|\blocation\.assign\s*\(|\bwindow\.open\s*\("#, in: code)
            if redirectMatches > 0 {
                increment(.autoRedirectOrPopup, by: redirectMatches)
            }

            let dynamicExecMatches = countMatches(pattern: #"\beval\s*\(|\bnew\s+Function\s*\(|\bdocument\.write\s*\("#, in: code)
            if dynamicExecMatches > 0 {
                increment(.dynamicCodeExecution, by: dynamicExecMatches)
            }
        }

        // 第三步页面标签级扫描
        // 1. <meta http-equiv="refresh"> -> 合并记入 .autoRedirectOrPopup (.high)
        let metaRefreshRegex = try? NSRegularExpression(
            pattern: #"(?i)<meta\b[^>]*http-equiv\s*=\s*["']?refresh["']?"#,
            options: []
        )
        if let metaRefreshRegex {
            let nsString = decommented as NSString
            let count = metaRefreshRegex.numberOfMatches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            if count > 0 {
                increment(.autoRedirectOrPopup, by: count)
            }
        }

        // 2. <form action="https://..."> -> .externalFormSubmission (.medium)
        let formRegex = try? NSRegularExpression(
            pattern: #"(?i)<form\b([^>]*)>"#,
            options: []
        )
        let formActionRegex = try? NSRegularExpression(
            pattern: #"(?i)\baction\s*=\s*(?:"\s*((?:https?:|//)[^"'\s>]+)\s*"|'\s*((?:https?:|//)[^"'\s>]+)\s*'|((?:https?:|//)[^\s>]+))"#,
            options: []
        )
        if let formRegex, let formActionRegex {
            let nsString = decommented as NSString
            let matches = formRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                let attrsRange = match.range(at: 1)
                guard attrsRange.location != NSNotFound else { continue }
                let attrs = nsString.substring(with: attrsRange)
                let attrsNSString = attrs as NSString
                let actionMatches = formActionRegex.matches(in: attrs, options: [], range: NSRange(location: 0, length: attrsNSString.length))
                for aMatch in actionMatches {
                    increment(.externalFormSubmission)
                    let urlStr: String
                    if aMatch.range(at: 1).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 1))
                    } else if aMatch.range(at: 2).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 2))
                    } else if aMatch.range(at: 3).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 3))
                    } else {
                        urlStr = ""
                    }
                    if let domain = extractDomain(from: urlStr) {
                        externalDomains.insert(domain)
                    }
                }
            }
        }

        // 3. <(?:iframe|object|embed)...> -> .externalIframeOrObject (.medium)
        let embedTagRegex = try? NSRegularExpression(
            pattern: #"(?i)<(iframe|object|embed)\b([^>]*)>"#,
            options: []
        )
        let embedAttrRegex = try? NSRegularExpression(
            pattern: #"(?i)\b(src|data)\s*=\s*(?:"\s*((?:https?:|//)[^"'\s>]+)\s*"|'\s*((?:https?:|//)[^"'\s>]+)\s*'|((?:https?:|//)[^\s>]+))"#,
            options: []
        )
        if let embedTagRegex, let embedAttrRegex {
            let nsString = decommented as NSString
            let matches = embedTagRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                let attrsRange = match.range(at: 2)
                guard attrsRange.location != NSNotFound else { continue }
                let attrs = nsString.substring(with: attrsRange)
                let attrsNSString = attrs as NSString
                let attrMatches = embedAttrRegex.matches(in: attrs, options: [], range: NSRange(location: 0, length: attrsNSString.length))
                for aMatch in attrMatches {
                    increment(.externalIframeOrObject)
                    let urlStr: String
                    if aMatch.range(at: 2).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 2))
                    } else if aMatch.range(at: 3).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 3))
                    } else if aMatch.range(at: 4).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 4))
                    } else {
                        urlStr = ""
                    }
                    if let domain = extractDomain(from: urlStr) {
                        externalDomains.insert(domain)
                    }
                }
            }
        }

        // 4. 外部资源引用（img, link, source, video, audio, track 与 CSS 中的 url / @import）
        let resourceTagRegex = try? NSRegularExpression(
            pattern: #"(?i)<(img|link|source|video|audio|track)\b([^>]*)>"#,
            options: []
        )
        let resourceAttrRegex = try? NSRegularExpression(
            pattern: #"(?i)\b(src|href|poster)\s*=\s*(?:"\s*(https?://[^"'\s>]+|//[^"'\s>]+)\s*"|'\s*(https?://[^"'\s>]+|//[^"'\s>]+)\s*'|(https?://[^"'\s>]+|//[^"'\s>]+))"#,
            options: []
        )
        if let resourceTagRegex, let resourceAttrRegex {
            let nsString = decommented as NSString
            let matches = resourceTagRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                let attrsRange = match.range(at: 2)
                guard attrsRange.location != NSNotFound else { continue }
                let attrs = nsString.substring(with: attrsRange)
                let attrsNSString = attrs as NSString
                let attrMatches = resourceAttrRegex.matches(in: attrs, options: [], range: NSRange(location: 0, length: attrsNSString.length))
                for aMatch in attrMatches {
                    increment(.externalResource)
                    let urlStr: String
                    if aMatch.range(at: 2).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 2))
                    } else if aMatch.range(at: 3).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 3))
                    } else if aMatch.range(at: 4).location != NSNotFound {
                        urlStr = attrsNSString.substring(with: aMatch.range(at: 4))
                    } else {
                        urlStr = ""
                    }
                    if let domain = extractDomain(from: urlStr) {
                        externalDomains.insert(domain)
                    }
                }
            }
        }

        // CSS 中的 url(...) 与 @import
        let cssURLRegex = try? NSRegularExpression(
            pattern: #"(?i)(?:@import\s+(?:url\(\s*)?["']|url\(\s*["']?)(https?://[^"'\)\s]+|//[^"'\)\s]+)"#,
            options: []
        )
        if let cssURLRegex {
            let nsString = decommented as NSString
            let matches = cssURLRegex.matches(in: decommented, options: [], range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                increment(.externalResource)
                let urlRange = match.range(at: 1)
                if urlRange.location != NSNotFound {
                    let urlStr = nsString.substring(with: urlRange)
                    if let domain = extractDomain(from: urlStr) {
                        externalDomains.insert(domain)
                    }
                }
            }
        }

        // 第四步排序与去重
        let kindOrder: [SecurityFindingKind: Int] = Dictionary(
            uniqueKeysWithValues: SecurityFindingKind.allCases.enumerated().map { ($0.element, $0.offset) }
        )

        var findings: [SecurityFinding] = []
        for kind in SecurityFindingKind.allCases {
            if let count = counts[kind], count > 0 {
                findings.append(
                    SecurityFinding(
                        id: kind.rawValue,
                        kind: kind,
                        severity: kind.defaultSeverity,
                        title: kind.defaultTitle,
                        detail: kind.defaultDetail,
                        count: count
                    )
                )
            }
        }

        findings.sort { f1, f2 in
            if f1.severity != f2.severity {
                return f1.severity > f2.severity
            }
            return (kindOrder[f1.kind] ?? 0) < (kindOrder[f2.kind] ?? 0)
        }

        let sortedDomains = Array(externalDomains).sorted()

        return HTMLSecurityReport(findings: findings, externalDomains: sortedDomains)
    }

    private static func isDataScriptType(_ type: String) -> Bool {
        let t = type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.contains("json") || t.contains("template") || t == "text/html" || t == "text/plain" {
            return true
        }
        return false
    }

    private static func countMatches(pattern: String, in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return 0 }
        let nsString = text as NSString
        return regex.numberOfMatches(in: text, options: [], range: NSRange(location: 0, length: nsString.length))
    }

    private static func extractDomain(from rawURL: String) -> String? {
        var str = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !str.isEmpty else { return nil }
        if str.hasPrefix("//") {
            str = "https:" + str
        }
        guard str.hasPrefix("http://") || str.hasPrefix("https://") else {
            return nil
        }
        if let url = URL(string: str), let host = url.host {
            let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return trimmed.isEmpty ? nil : trimmed
        }
        if let regex = try? NSRegularExpression(pattern: #"^https?://([^/?#:\s]+)"#, options: .caseInsensitive) {
            let nsRange = NSRange(str.startIndex..<str.endIndex, in: str)
            if let match = regex.firstMatch(in: str, options: [], range: nsRange),
               let r = Range(match.range(at: 1), in: str) {
                let host = String(str[r]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return host.isEmpty ? nil : host
            }
        }
        return nil
    }
}
