import Foundation

public enum ImageAssetHelper {
    /// 根据文件扩展名返回标准图片 MIME 类型（png/jpg/jpeg/gif/svg/webp/avif，其余默认 image/png）
    public static func mimeType(forPathExtension ext: String) -> String {
        let cleanExt = ext
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()

        switch cleanExt {
        case "png":
            return "image/png"
        case "jpg", "jpeg":
            return "image/jpeg"
        case "gif":
            return "image/gif"
        case "svg":
            return "image/svg+xml"
        case "webp":
            return "image/webp"
        case "avif":
            return "image/avif"
        default:
            return "image/png"
        }
    }

    /// 构造标准 Base64 Data URI：`data:<mimeType>;base64,<base64>`
    public static func buildDataURI(mimeType: String, data: Data) -> String {
        let base64 = data.base64EncodedString()
        return "data:\(mimeType);base64,\(base64)"
    }

    /// 清理 Alt 文本：去除换行符与多余首尾空白，限制最长 200 字符
    public static func sanitizeAltText(_ raw: String) -> String {
        let stripped = raw.filter { !$0.isNewline }
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 200 {
            return String(trimmed.prefix(200))
        }
        return trimmed
    }

    /// 规范化图片宽度百分比（限制在 10...100，返回如 "75%"）
    public static func widthPercentageCSS(_ percent: Int) -> String {
        let clamped = min(max(percent, 10), 100)
        return "\(clamped)%"
    }
}
