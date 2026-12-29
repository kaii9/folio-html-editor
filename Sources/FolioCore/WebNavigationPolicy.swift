import Foundation

public enum WebNavigationDecision: Equatable, Sendable {
    /// 允许在 WKWebView 内部继续加载（如主文档 folio-doc://、嵌入式 <iframe> 播放页等）
    case allowInWebView
    /// 取消 WebView 内跳转，交给系统默认程序打开（仅限用户主动点击触发的链接）
    case openExternally
    /// 静默取消拦截（如脚本/meta-refresh 自动跳转、非用户触发弹窗、iframe 尝试拉起自定义 App Scheme）
    case cancelSilently
}

public enum WebNavigationPolicy {
    /// 根据目标 URL、框架层级与是否为用户主动点击，决定 WKWebView 导航策略
    /// - Parameters:
    ///   - url: 目标 URL
    ///   - isMainFrame: `navigationAction.targetFrame?.isMainFrame`（true = 主框架，false = 子框架/iframe，nil = 新窗口 target="_blank"/window.open）
    ///   - isLinkActivated: `navigationAction.navigationType == .linkActivated`
    public static func decide(
        url: URL?,
        isMainFrame: Bool?,
        isLinkActivated: Bool
    ) -> WebNavigationDecision {
        guard let url = url else {
            return .allowInWebView
        }

        let scheme = url.scheme?.lowercased() ?? ""

        if isMainFrame == false {
            let allowedSubframeSchemes: Set<String> = ["http", "https", "folio-doc", "about", "data", "blob"]
            if allowedSubframeSchemes.contains(scheme) {
                return .allowInWebView
            } else {
                return .cancelSilently
            }
        } else if isMainFrame == nil {
            let allowedNewWindowSchemes: Set<String> = ["http", "https", "mailto", "file", "folio-doc"]
            if isLinkActivated && allowedNewWindowSchemes.contains(scheme) {
                return .openExternally
            } else {
                return .cancelSilently
            }
        } else {
            // isMainFrame == true
            if isLinkActivated {
                return .openExternally
            } else {
                let allowedMainFrameSchemes: Set<String> = ["folio-doc", "about", "data", "blob"]
                if allowedMainFrameSchemes.contains(scheme) {
                    return .allowInWebView
                } else {
                    return .cancelSilently
                }
            }
        }
    }
}
