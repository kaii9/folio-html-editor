import AppKit
import SwiftUI
import FolioCore

public final class InspectorViewModel: ObservableObject {
    @Published public var selectedTab: Int = 0 // 0: 元素, 1: 主题, 2: CSS
    @Published public var selectedTag: String = "p"
    @Published public var elementID: String = ""
    @Published public var classList: [String] = []
    @Published public var newClassInput: String = ""

    @Published public var textAlign: String = "left"
    @Published public var fontSize: String = "16px"
    @Published public var marginTop: Double = 8
    @Published public var marginBottom: Double = 8

    // V2-C TASK-07: Dual Scope & Box Model Sliders
    @Published public var rootVariables: [CSSVariable] = []
    @Published public var applyToClassScope: Bool = false
    @Published public var selectedClassForScope: String = ""
    @Published public var paddingValue: Double = 0
    @Published public var borderRadiusValue: Double = 0
    public var hasExplicitPadding: Bool = false
    public var hasExplicitBorderRadius: Bool = false
    public var hasExplicitTextAlign: Bool = false
    public var hasExplicitMarginTop: Bool = false
    public var hasExplicitMarginBottom: Bool = false

    @Published public var styleBlocks: [StyleBlock] = []
    @Published public var editedCSSList: [String] = []

    public var onUpdateElement: ((String, [String], [String: String]) -> Void)?
    public var onUpdateCSS: ((Int, String) -> Void)?
    public var onAppendCSSBlock: (() -> Void)?
    public var onUpdateRootVariable: ((String, String) -> Void)?
    public var onUpdateClassRule: ((String, [String: String]) -> Void)?
    public var onInsertBaseTheme: (() -> Void)?

    public init() {}

    public func updateElement(tag: String, id: String, classes: [String], styles: [String: String]) {
        self.selectedTag = tag
        self.elementID = id
        self.classList = classes
        self.selectedClassForScope = classes.first ?? ""
        if classes.isEmpty {
            self.applyToClassScope = false
        }

        if let align = styles["text-align"] {
            self.textAlign = align
            self.hasExplicitTextAlign = true
        } else {
            self.textAlign = "left"
            self.hasExplicitTextAlign = false
        }
        if let fs = styles["font-size"] {
            self.fontSize = fs
        }
        if let mt = parseNumericPixelValue(styles["margin-top"]) {
            self.marginTop = mt
            self.hasExplicitMarginTop = true
        } else {
            self.marginTop = 8
            self.hasExplicitMarginTop = false
        }
        if let mb = parseNumericPixelValue(styles["margin-bottom"]) {
            self.marginBottom = mb
            self.hasExplicitMarginBottom = true
        } else {
            self.marginBottom = 8
            self.hasExplicitMarginBottom = false
        }
        if let pad = parseNumericPixelValue(styles["padding"]) {
            self.paddingValue = pad
            self.hasExplicitPadding = true
        } else {
            self.paddingValue = 0
            self.hasExplicitPadding = false
        }
        if let rad = parseNumericPixelValue(styles["border-radius"]) {
            self.borderRadiusValue = rad
            self.hasExplicitBorderRadius = true
        } else {
            self.borderRadiusValue = 0
            self.hasExplicitBorderRadius = false
        }
    }

    public func updateStyles(blocks: [StyleBlock]) {
        self.styleBlocks = blocks
        self.editedCSSList = blocks.map { $0.css }
        let combined = blocks.map { "<style>\($0.css)</style>" }.joined(separator: "\n")
        self.rootVariables = StyleBlockManager.extractRootVariables(from: combined)
    }

    public func updateRootVariables(_ vars: [CSSVariable]) {
        self.rootVariables = vars
    }

    private func parseNumericPixelValue(_ val: String?) -> Double? {
        guard let val = val?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty else { return nil }
        let scanner = Scanner(string: val)
        if let num = scanner.scanDouble() {
            return num
        }
        return nil
    }
}

public struct InspectorView: View {
    @ObservedObject public var viewModel: InspectorViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var languageRevision: Int = 0

    public init(viewModel: InspectorViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let _ = languageRevision
        VStack(spacing: 0) {
            headerView

            if viewModel.selectedTab == 0 {
                elementInspectorTab
            } else if viewModel.selectedTab == 1 {
                themeInspectorTab
            } else {
                cssInspectorTab
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bar)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }

    // MARK: - 32pt Header

    private var headerView: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                tabButton(title: FolioL10n.text("元素", "Element"), tabIndex: 0, tip: FolioL10n.text("元素属性检查器", "Element Inspector"))
                tabButton(title: FolioL10n.text("主题", "Theme"), tabIndex: 1, tip: FolioL10n.text("主题变量与可视化调色", "Theme Variables & Color Palette"))
                tabButton(title: "CSS", tabIndex: 2, tip: FolioL10n.text("文档样式块检查器", "Document Style Block Inspector"))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(FolioColors.secondaryBar)
        .background(.bar)
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    private func tabButton(title: String, tabIndex: Int, tip: String) -> some View {
        let isSelected = viewModel.selectedTab == tabIndex
        return Button {
            let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.14)
            withAnimation(anim) {
                viewModel.selectedTab = tabIndex
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? FolioColors.subtleActive : .clear)
                )
        }
        .buttonStyle(.plain)
        .help(tip)
        .accessibilityLabel(tip)
    }

    // MARK: - Element Tab

    private var elementInspectorTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Section 1: Tag & ID
                VStack(alignment: .leading, spacing: 8) {
                    Text(FolioL10n.text("标签与标识符", "Tag & Identifier"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Text(FolioL10n.text("标签", "Tag"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .leading)

                        Text("<\(viewModel.selectedTag)>")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )

                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Text("ID")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .leading)

                        TextField("element-id", text: $viewModel.elementID)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                    .strokeBorder(FolioColors.hairline, lineWidth: 1)
                            )
                            .onSubmit {
                                viewModel.onUpdateElement?(viewModel.elementID, viewModel.classList, [:])
                            }
                    }
                }

                FolioHairline(.horizontal)

                // Section 2: Class Names
                VStack(alignment: .leading, spacing: 8) {
                    Text(FolioL10n.text("CLASS 类名", "Class Names"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if viewModel.classList.isEmpty {
                        Text(FolioL10n.text("无类名", "No classes"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary.opacity(0.8))
                    } else {
                        FlowLayout(spacing: 6) {
                            ForEach(viewModel.classList, id: \.self) { cls in
                                ClassChipView(
                                    name: cls,
                                    isSelectedForScope: viewModel.selectedClassForScope == cls,
                                    onSelect: {
                                        viewModel.selectedClassForScope = cls
                                    },
                                    onDelete: {
                                        viewModel.classList.removeAll(where: { $0 == cls })
                                        if viewModel.selectedClassForScope == cls {
                                            viewModel.selectedClassForScope = viewModel.classList.first ?? ""
                                        }
                                        if viewModel.classList.isEmpty {
                                            viewModel.applyToClassScope = false
                                        }
                                        viewModel.onUpdateElement?(viewModel.elementID, viewModel.classList, [:])
                                    }
                                )
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        TextField(FolioL10n.text("添加类名...", "Add class..."), text: $viewModel.newClassInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                    .strokeBorder(FolioColors.hairline, lineWidth: 1)
                            )
                            .onSubmit {
                                addClass()
                            }

                        Button {
                            addClass()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 7, verticalPadding: 4))
                        .help(FolioL10n.text("添加类名", "Add Class"))
                        .accessibilityLabel(FolioL10n.text("添加类名", "Add Class"))
                    }
                }

                FolioHairline(.horizontal)

                // Section 3: Quick Typography & Style Adjustments
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(FolioL10n.text("快捷排版与样式", "Quick Typography & Styles"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Spacer()

                        if !viewModel.classList.isEmpty {
                            scopeCapsule
                        }
                    }

                    // Text Alignment (4 icon buttons)
                    HStack(spacing: 8) {
                        Text(FolioL10n.text("对齐", "Align"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .leading)

                        HStack(spacing: 4) {
                            alignmentButton(mode: "left", icon: "text.alignleft", tip: FolioL10n.text("左对齐", "Align Left"))
                            alignmentButton(mode: "center", icon: "text.aligncenter", tip: FolioL10n.text("居中对齐", "Align Center"))
                            alignmentButton(mode: "right", icon: "text.alignright", tip: FolioL10n.text("右对齐", "Align Right"))
                            alignmentButton(mode: "justify", icon: "text.justify", tip: FolioL10n.text("两端对齐", "Justify"))
                        }

                        Spacer()
                    }

                    // Top Margin
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(FolioL10n.text("上边距", "Margin Top"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(viewModel.marginTop)) px")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.marginTop, in: 0...48, step: 2) { _ in
                            viewModel.hasExplicitMarginTop = true
                            commitElementChanges()
                        }
                    }

                    // Bottom Margin
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(FolioL10n.text("下边距", "Margin Bottom"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(viewModel.marginBottom)) px")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.marginBottom, in: 0...48, step: 2) { _ in
                            viewModel.hasExplicitMarginBottom = true
                            commitElementChanges()
                        }
                    }

                    // Padding (0...36)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(FolioL10n.text("内边距", "Padding"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(viewModel.paddingValue)) px")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.paddingValue, in: 0...36, step: 2) { _ in
                            viewModel.hasExplicitPadding = true
                            commitElementChanges()
                        }
                    }

                    // Border Radius (0...24)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(FolioL10n.text("圆角", "Border Radius"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(viewModel.borderRadiusValue)) px")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.borderRadiusValue, in: 0...24, step: 2) { _ in
                            viewModel.hasExplicitBorderRadius = true
                            commitElementChanges()
                        }
                    }
                }

                Spacer(minLength: 16)
            }
            .padding(14)
        }
    }

    private var scopeCapsule: some View {
        HStack(spacing: 0) {
            Button {
                viewModel.applyToClassScope = false
            } label: {
                Text(FolioL10n.text("仅此元素", "This Element"))
                    .font(.system(size: 10.5, weight: !viewModel.applyToClassScope ? .semibold : .regular))
                    .foregroundStyle(!viewModel.applyToClassScope ? Color.primary : Color.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(!viewModel.applyToClassScope ? Color.primary.opacity(0.12) : Color.clear)
            }
            .buttonStyle(.plain)
            .help(FolioL10n.text("仅修改当前选中元素的内联样式", "Modify inline styles for this element only"))

            Button {
                viewModel.applyToClassScope = true
            } label: {
                HStack(spacing: 2) {
                    Text(FolioL10n.text("同步", "Sync"))
                    Text(".\(viewModel.selectedClassForScope)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                }
                .font(.system(size: 10.5, weight: viewModel.applyToClassScope ? .semibold : .regular))
                .foregroundStyle(viewModel.applyToClassScope ? Color.primary : Color.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(viewModel.applyToClassScope ? Color.primary.opacity(0.12) : Color.clear)
            }
            .buttonStyle(.plain)
            .help(FolioL10n.text("同步修改 .\(viewModel.selectedClassForScope) 规则到样式表", "Sync changes to .\(viewModel.selectedClassForScope) in stylesheet"))
        }
        .background(Color.primary.opacity(0.05))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(FolioColors.hairline, lineWidth: 1))
    }

    private func alignmentButton(mode: String, icon: String, tip: String) -> some View {
        Button {
            viewModel.textAlign = mode
            viewModel.hasExplicitTextAlign = true
            commitElementChanges()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(viewModel.textAlign == mode ? Color.primary : Color.secondary)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(FolioInteractiveButtonStyle(
            isSelected: viewModel.textAlign == mode,
            cornerRadius: FolioMetrics.cornerRadiusSM,
            horizontalPadding: 2,
            verticalPadding: 2
        ))
        .help(tip)
        .accessibilityLabel(tip)
    }

    // MARK: - Theme Tab

    private var themeInspectorTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if viewModel.rootVariables.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "paintpalette")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary.opacity(0.55))
                            .padding(.top, 36)

                        Text(FolioL10n.text("当前文档未定义 :root CSS 变量", "No :root CSS variables defined in document"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        Button {
                            viewModel.onInsertBaseTheme?()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .medium))
                                Text(FolioL10n.text("插入基础主题变量", "Insert Base Theme Variables"))
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 10, verticalPadding: 5))
                        .help(FolioL10n.text("向样式表中插入基础主题变量", "Insert base theme variables into stylesheet"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                } else {
                    // Section 1: Variables List
                    VStack(alignment: .leading, spacing: 10) {
                        Text(FolioL10n.text("CSS 变量", "CSS Variables"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)

                        VStack(spacing: 8) {
                            ForEach(viewModel.rootVariables) { variable in
                                variableRow(variable: variable)
                            }
                        }
                    }

                    FolioHairline(.horizontal)

                    // Section 2: Theme Presets
                    VStack(alignment: .leading, spacing: 8) {
                        Text(FolioL10n.text("主题预设", "Theme Presets"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            presetButton(name: FolioL10n.text("极简白", "Minimal White"), bg: "#ffffff", text: "#1d1d1f", accent: "#0071e3")
                            presetButton(name: FolioL10n.text("暖沙护眼", "Warm Sand"), bg: "#f8f4ec", text: "#2c261f", accent: "#b45309")
                            presetButton(name: FolioL10n.text("深空暗黑", "Space Dark"), bg: "#161618", text: "#f5f5f7", accent: "#0a84ff")
                            presetButton(name: FolioL10n.text("森林墨绿", "Forest Green"), bg: "#f5f8f6", text: "#1b2a22", accent: "#15803d")
                        }
                    }
                }

                Spacer(minLength: 16)
            }
            .padding(14)
        }
    }

    private func variableRow(variable: CSSVariable) -> some View {
        HStack(spacing: 8) {
            Text(variable.name)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            if variable.isColor {
                ColorPicker("", selection: bindingForVariableColor(variable), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 22, height: 22)

                TextField("#000000", text: bindingForVariableText(variable))
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .frame(width: 74)
                    .background(
                        RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                            .strokeBorder(FolioColors.hairline, lineWidth: 1)
                    )
                    .onSubmit {
                        if let current = viewModel.rootVariables.first(where: { $0.name == variable.name }) {
                            viewModel.onUpdateRootVariable?(variable.name, current.value)
                        }
                    }
            } else {
                TextField(FolioL10n.text("值", "Value"), text: bindingForVariableText(variable))
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .frame(width: 84)
                    .background(
                        RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                            .strokeBorder(FolioColors.hairline, lineWidth: 1)
                    )
                    .onSubmit {
                        if let current = viewModel.rootVariables.first(where: { $0.name == variable.name }) {
                            viewModel.onUpdateRootVariable?(variable.name, current.value)
                        }
                    }
            }
        }
    }

    private func bindingForVariableColor(_ variable: CSSVariable) -> Binding<Color> {
        Binding(
            get: {
                let currentVal = viewModel.rootVariables.first(where: { $0.name == variable.name })?.value ?? variable.value
                return Color(hex: currentVal) ?? Color.accentColor
            },
            set: { newColor in
                let hex = newColor.toHex()
                if let idx = viewModel.rootVariables.firstIndex(where: { $0.name == variable.name }) {
                    viewModel.rootVariables[idx].value = hex
                }
                viewModel.onUpdateRootVariable?(variable.name, hex)
            }
        )
    }

    private func bindingForVariableText(_ variable: CSSVariable) -> Binding<String> {
        Binding(
            get: {
                viewModel.rootVariables.first(where: { $0.name == variable.name })?.value ?? variable.value
            },
            set: { newVal in
                if let idx = viewModel.rootVariables.firstIndex(where: { $0.name == variable.name }) {
                    viewModel.rootVariables[idx].value = newVal
                }
                viewModel.onUpdateRootVariable?(variable.name, newVal)
            }
        )
    }

    private func presetButton(name: String, bg: String, text: String, accent: String) -> some View {
        Button {
            applyPreset(bg: bg, text: text, accent: accent)
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    Circle()
                        .fill(Color(hex: bg) ?? .white)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().strokeBorder(FolioColors.hairline, lineWidth: 0.5))
                    Circle()
                        .fill(Color(hex: text) ?? .black)
                        .frame(width: 8, height: 8)
                    Circle()
                        .fill(Color(hex: accent) ?? .blue)
                        .frame(width: 8, height: 8)
                }

                Text(name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.primary)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                    .strokeBorder(FolioColors.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(FolioL10n.text("应用 \(name) 预设", "Apply \(name) preset"))
    }

    private func applyPreset(bg: String, text: String, accent: String) {
        let skipKeywords = ["border", "shadow", "soft", "muted", "code", "hover", "card", "surface", "subtle", "dim", "badge", "tag"]

        for i in 0..<viewModel.rootVariables.count {
            let v = viewModel.rootVariables[i]
            let lower = v.name.lowercased()

            if skipKeywords.contains(where: { lower.contains($0) }) {
                continue
            }

            if lower == "--bg" || lower == "--background" || lower == "--page-bg" || lower.hasSuffix("-bg") || lower.hasSuffix("-background") {
                viewModel.rootVariables[i].value = bg
                viewModel.onUpdateRootVariable?(v.name, bg)
            } else if lower == "--text" || lower == "--fg" || lower == "--ink" || lower == "--text-color" || lower == "--foreground" {
                viewModel.rootVariables[i].value = text
                viewModel.onUpdateRootVariable?(v.name, text)
            } else if lower == "--accent" || lower == "--primary" || lower == "--brand" || lower == "--link" || lower == "--accent-color" {
                viewModel.rootVariables[i].value = accent
                viewModel.onUpdateRootVariable?(v.name, accent)
            }
        }
    }

    // MARK: - CSS Tab

    private var cssInspectorTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if viewModel.styleBlocks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "curlybraces")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary.opacity(0.55))
                            .padding(.top, 36)

                        Text(FolioL10n.text("当前文档没有 <style> 样式块", "No <style> blocks in current document"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        Button {
                            viewModel.onAppendCSSBlock?()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .medium))
                                Text(FolioL10n.text("新建 <style>", "New <style>"))
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 10, verticalPadding: 5))
                        .help(FolioL10n.text("添加新的 style 标签", "Add new style tag"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                } else {
                    ForEach(Array(viewModel.styleBlocks.enumerated()), id: \.offset) { index, block in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(FolioL10n.text("样式块 #\(index + 1)", "Style Block #\(index + 1)"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                if !block.id.isEmpty {
                                    Text("(\(block.id))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary.opacity(0.7))
                                }
                                Spacer()
                            }

                            TextEditor(text: bindingForCSS(at: index))
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(minHeight: 160)
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                        .fill(Color.primary.opacity(0.04))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                        .strokeBorder(FolioColors.hairline, lineWidth: 1)
                                )
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func bindingForCSS(at index: Int) -> Binding<String> {
        Binding(
            get: {
                if index < viewModel.editedCSSList.count {
                    return viewModel.editedCSSList[index]
                }
                return index < viewModel.styleBlocks.count ? viewModel.styleBlocks[index].css : ""
            },
            set: { newVal in
                while viewModel.editedCSSList.count <= index {
                    viewModel.editedCSSList.append("")
                }
                viewModel.editedCSSList[index] = newVal
                viewModel.onUpdateCSS?(index, newVal)
            }
        )
    }

    private func addClass() {
        let trimmed = viewModel.newClassInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !viewModel.classList.contains(trimmed) {
            viewModel.classList.append(trimmed)
            if viewModel.selectedClassForScope.isEmpty {
                viewModel.selectedClassForScope = trimmed
            }
            viewModel.onUpdateElement?(viewModel.elementID, viewModel.classList, [:])
        }
        viewModel.newClassInput = ""
    }

    private func commitElementChanges() {
        var styles: [String: String] = [:]
        if viewModel.hasExplicitTextAlign {
            styles["text-align"] = viewModel.textAlign
        }
        if viewModel.hasExplicitMarginTop {
            styles["margin-top"] = "\(Int(viewModel.marginTop))px"
        }
        if viewModel.hasExplicitMarginBottom {
            styles["margin-bottom"] = "\(Int(viewModel.marginBottom))px"
        }
        if viewModel.hasExplicitPadding || viewModel.paddingValue > 0 {
            styles["padding"] = "\(Int(viewModel.paddingValue))px"
        }
        if viewModel.hasExplicitBorderRadius || viewModel.borderRadiusValue > 0 {
            styles["border-radius"] = "\(Int(viewModel.borderRadiusValue))px"
        }

        if viewModel.applyToClassScope && !viewModel.selectedClassForScope.isEmpty {
            guard !styles.isEmpty else { return }
            viewModel.onUpdateClassRule?(viewModel.selectedClassForScope, styles)
        } else {
            viewModel.onUpdateElement?(viewModel.elementID, viewModel.classList, styles)
        }
    }
}

// MARK: - Color Hex Conversion

private extension Color {
    init?(hex: String) {
        var str = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.hasPrefix("#") {
            str.removeFirst()
        }
        var int: UInt64 = 0
        guard Scanner(string: str).scanHexInt64(&int) else { return nil }
        let r, g, b, a: Double
        switch str.count {
        case 3:
            r = Double((int >> 8) * 17) / 255.0
            g = Double(((int >> 4) & 0xF) * 17) / 255.0
            b = Double((int & 0xF) * 17) / 255.0
            a = 1.0
        case 4:
            r = Double((int >> 12) * 17) / 255.0
            g = Double(((int >> 8) & 0xF) * 17) / 255.0
            b = Double(((int >> 4) & 0xF) * 17) / 255.0
            a = Double((int & 0xF) * 17) / 255.0
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
            a = 1.0
        case 8:
            r = Double((int >> 24) & 0xFF) / 255.0
            g = Double((int >> 16) & 0xFF) / 255.0
            b = Double((int >> 8) & 0xFF) / 255.0
            a = Double(int & 0xFF) / 255.0
        default:
            return nil
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    func toHex() -> String {
        let nsColor = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
        let r = Int(round(max(0, min(1, nsColor.redComponent)) * 255))
        let g = Int(round(max(0, min(1, nsColor.greenComponent)) * 255))
        let b = Int(round(max(0, min(1, nsColor.blueComponent)) * 255))
        return String(format: "#%02x%02x%02x", r, g, b)
    }
}

// MARK: - Class Chip View

private struct ClassChipView: View {
    let name: String
    let isSelectedForScope: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: 3) {
                    if isSelectedForScope {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(name)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(isSelectedForScope ? Color.accentColor : Color.primary)
                }
            }
            .buttonStyle(.plain)
            .help(FolioL10n.text("选择 .\(name) 作为样式同步作用域", "Select .\(name) as style sync scope"))

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(isHovered ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(FolioL10n.text("移除类名 \(name)", "Remove class \(name)"))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                .fill(isHovered ? FolioColors.subtleActive : FolioColors.subtleHover)
        )
        .overlay(
            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                .strokeBorder(isSelectedForScope ? Color.accentColor.opacity(0.4) : Color.clear, lineWidth: 1)
        )
        .onHover { isHovered = $0 }
    }
}

// MARK: - Flow Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 200
        var height: CGFloat = 0
        var x: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                height += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        height += rowHeight
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
