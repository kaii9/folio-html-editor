import Foundation
import CoreGraphics

public enum WindowTabCycleMath {
    /// 在有序文档窗口 ID 列表中，计算当前窗口按前向/反向切换的下一个目标 ID。
    /// - 列表少于 2 个元素返回 nil；
    /// - 若 currentID 不在列表中，forward 返回首项、backward 返回末项；
    /// - 否则按环形索引移动 +1（forward）或 -1（backward）。
    public static func nextTargetID<ID: Equatable>(
        orderedIDs: [ID],
        currentID: ID?,
        backward: Bool = false
    ) -> ID? {
        guard orderedIDs.count >= 2 else { return nil }

        guard let currentID, let currentIndex = orderedIDs.firstIndex(of: currentID) else {
            return backward ? orderedIDs.last : orderedIDs.first
        }

        if backward {
            let nextIndex = (currentIndex - 1 + orderedIDs.count) % orderedIDs.count
            return orderedIDs[nextIndex]
        } else {
            let nextIndex = (currentIndex + 1) % orderedIDs.count
            return orderedIDs[nextIndex]
        }
    }

    /// 判断屏幕坐标点是否落在目标窗口的顶部横幅拖放合并热区内（macOS 屏幕坐标系：原点在左下角，Y 轴向上增长）。
    /// - 目标窗口顶部横幅热区为 x ∈ [minX, maxX] 且 y ∈ [maxY - topBannerHeight, maxY]
    public static func isPointInMergeDropZone(
        point: CGPoint,
        targetWindowFrame: CGRect,
        topBannerHeight: CGFloat = 68.0
    ) -> Bool {
        guard !targetWindowFrame.isEmpty, !targetWindowFrame.isNull, topBannerHeight > 0 else {
            return false
        }

        let minX = targetWindowFrame.minX
        let maxX = targetWindowFrame.maxX
        let maxY = targetWindowFrame.maxY
        let minY = maxY - topBannerHeight

        return point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
}
