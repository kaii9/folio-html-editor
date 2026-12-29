import Foundation

public struct SnapshotTileRect: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum ImageExportMath {
    public static let defaultScale: Double = 2.0
    public static let defaultMaxTileHeight: Double = 2000.0
    public static let defaultMaxTotalHeight: Double = 24000.0

    /// 限制导出缩放倍率在 [1.0, 3.0]
    public static func clampedScale(_ scale: Double) -> Double {
        if scale.isNaN {
            return defaultScale
        }
        if scale < 1.0 {
            return 1.0
        } else if scale > 3.0 {
            return 3.0
        } else {
            return scale
        }
    }

    /// 将整页内容高度切分为连续不重叠的纵向分片矩形；
    /// - 若 contentWidth <= 0 或 contentHeight <= 0 返回空数组；
    /// - 总高度超过 maxTotalHeight 时安全截断至 maxTotalHeight（防止 OOM）；
    /// - 每片高度不超过 max(100, min(viewportHeight, maxTileHeight))，最后一片精确覆盖剩余高度。
    public static func computeVerticalTiles(
        contentWidth: Double,
        contentHeight: Double,
        viewportHeight: Double,
        maxTileHeight: Double = defaultMaxTileHeight,
        maxTotalHeight: Double = defaultMaxTotalHeight
    ) -> [SnapshotTileRect] {
        guard contentWidth > 0, contentHeight > 0, maxTotalHeight > 0 else {
            return []
        }

        let effectiveTotalHeight = min(contentHeight, maxTotalHeight)
        let stepHeight = max(100.0, min(viewportHeight, maxTileHeight))

        var tiles: [SnapshotTileRect] = []
        var currentY: Double = 0.0

        while currentY < effectiveTotalHeight {
            let remaining = effectiveTotalHeight - currentY
            let tileHeight = min(stepHeight, remaining)
            tiles.append(
                SnapshotTileRect(
                    x: 0.0,
                    y: currentY,
                    width: contentWidth,
                    height: tileHeight
                )
            )
            currentY += tileHeight
        }

        return tiles
    }
}
