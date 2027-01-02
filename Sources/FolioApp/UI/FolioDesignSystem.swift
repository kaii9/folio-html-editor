import SwiftUI
import FolioCore

public enum FolioMetrics {
    public static let defaultWindowWidth: CGFloat = 1220
    public static let defaultWindowHeight: CGFloat = 750
    public static let toolbarHeight: CGFloat = CGFloat(WindowChromeMetrics.compactToolbarHeight)
    public static let paneHeaderHeight: CGFloat = CGFloat(WindowChromeMetrics.compactPaneHeaderHeight)
    public static let statusBarHeight: CGFloat = CGFloat(WindowChromeMetrics.compactStatusBarHeight)
    public static let sidebarWidth: CGFloat = 200
    public static let inspectorWidth: CGFloat = 272
    public static let dividerHitWidth: CGFloat = 12
    public static let trafficLightLeadingInset: CGFloat = CGFloat(WindowChromeMetrics.trafficLightLeadingInset)
    public static let cornerRadiusSM: CGFloat = 6
    public static let cornerRadiusMD: CGFloat = 9
    public static let cornerRadiusLG: CGFloat = 12
}

public enum FolioColors {
    public static let hairline: Color = Color.primary.opacity(0.08)
    public static let subtleHover: Color = Color.primary.opacity(0.055)
    public static let subtleActive: Color = Color.primary.opacity(0.09)
    public static let glassTrack: Color = Color.primary.opacity(0.05)
    public static let glassBorder: Color = Color.primary.opacity(0.10)
    public static let glassHighlight: Color = Color.white.opacity(0.45)
    public static let secondaryBar: Color = Color.primary.opacity(0.028)
    public static let controlGroupBackground: Color = Color.primary.opacity(0.042)
    public static let controlGroupBorder: Color = Color.primary.opacity(0.08)
}

public struct FolioInteractiveButtonStyle: ButtonStyle {
    public var isSelected: Bool
    public var cornerRadius: CGFloat
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat

    public init(
        isSelected: Bool = false,
        cornerRadius: CGFloat = FolioMetrics.cornerRadiusSM,
        horizontalPadding: CGFloat = 8,
        verticalPadding: CGFloat = 5
    ) {
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        FolioInteractiveButtonBody(
            configuration: configuration,
            isSelected: isSelected,
            cornerRadius: cornerRadius,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }
}

private struct FolioInteractiveButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    let cornerRadius: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var backgroundColor: Color {
        if configuration.isPressed {
            return FolioColors.subtleActive
        } else if isSelected {
            return isHovered ? FolioColors.subtleActive : FolioColors.subtleHover
        } else if isHovered {
            return FolioColors.subtleHover
        } else {
            return Color.clear
        }
    }

    var body: some View {
        configuration.label
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(backgroundColor)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.97 : 1.0))
            .animation(
                reduceMotion ? nil : (configuration.isPressed ? .easeOut(duration: 0.05) : .easeOut(duration: 0.09)),
                value: configuration.isPressed
            )
            .onHover { hovering in
                if reduceMotion {
                    isHovered = hovering
                } else {
                    withAnimation(.easeOut(duration: 0.12)) {
                        isHovered = hovering
                    }
                }
            }
    }
}

public struct FolioGlassPillModifier: ViewModifier {
    public var cornerRadius: CGFloat

    public init(cornerRadius: CGFloat = FolioMetrics.cornerRadiusMD) {
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(FolioColors.glassHighlight, lineWidth: 0.5)
                            .padding(0.5)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(FolioColors.glassBorder, lineWidth: 1.0)
                    }
            }
    }
}

public extension View {
    func folioGlassPill(cornerRadius: CGFloat = FolioMetrics.cornerRadiusMD) -> some View {
        modifier(FolioGlassPillModifier(cornerRadius: cornerRadius))
    }
}

public struct FolioHairline: View {
    public enum Axis {
        case horizontal
        case vertical
    }

    public var axis: Axis

    public init(_ axis: Axis = .horizontal) {
        self.axis = axis
    }

    public var body: some View {
        Rectangle()
            .fill(FolioColors.hairline)
            .frame(
                width: axis == .vertical ? 1 : nil,
                height: axis == .horizontal ? 1 : nil
            )
    }
}
