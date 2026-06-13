/**
 @SkillID QuickNavSettingsView
 @Description SwiftUI 设置界面，按 Pencil 中 Visible settings panel 的结构实现深色侧边栏和可操作设置项。
 @Capabilities 切换 General/Menu/Actions/Permissions/Advanced 页面、启用禁用 QuickNav、调节菜单几何参数、打开配置文件、重载配置、跳转辅助功能设置。
 @LastUpdatedBy Codex
 */
import AppKit
import QuickNavCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    private enum Layout {
        static let minWindowWidth: CGFloat = 556
        static let minWindowHeight: CGFloat = 590
        static let sidebarWidth: CGFloat = 190
    }

    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    let reloadConfig: () -> Void
    let openConfigFile: () -> Void
    let openConfigFolder: () -> Void
    let openAccessibilitySettings: () -> Void
    let applyHotKey: (HotKeyConfig) -> Void
    let applyTheme: (ThemeConfig) -> Void
    let applyMenu: (QuickNavMenuConfig) -> Void

    @State private var selectedSection: SettingsSection = .general
    @State private var menuEditorDraft: MenuItemEditorDraft?
    private var palette: ThemePalette { appState.themePalette(for: colorScheme) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            content
        }
        .frame(
            minWidth: Layout.minWindowWidth,
            maxWidth: .infinity,
            minHeight: Layout.minWindowHeight,
            maxHeight: .infinity
        )
        .background(palette.surface)
        .background(WindowAppearanceSync(mode: appState.themeConfig.mode))
        .preferredColorScheme(appState.themeConfig.mode.preferredColorScheme)
        .sheet(item: $menuEditorDraft) { draft in
            MenuItemEditorSheet(
                initialDraft: draft,
                palette: palette,
                onCancel: {
                    menuEditorDraft = nil
                },
                onSave: { savedDraft in
                    saveMenuItem(from: savedDraft)
                    menuEditorDraft = nil
                }
            )
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(SettingsSection.allCases) { section in
                SettingsNavRow(section: section, isActive: section == selectedSection, palette: palette)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    selectedSection = section
                }
            }

            Spacer()
        }
        .padding(.top, 64)
        .padding(.horizontal, 17)
        .padding(.bottom, 22)
        .frame(width: Layout.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(palette.sidebar)
    }

    @ViewBuilder
    private var content: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 22) {
                header

                switch selectedSection {
                case .general:
                    generalSection
                case .menu:
                    menuSection
                case .theme:
                    themeSection
                case .actions:
                    actionsSection
                case .advanced:
                    advancedSection
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 72)
            .padding(.horizontal, 36)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surface)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(selectedSection.title)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            Text(selectedSection.description)
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var generalSection: some View {
        VStack(spacing: 14) {
            HotKeyRecorderRow(
                currentText: appState.hotKeyDisplay,
                isRecording: $appState.isRecordingHotKey,
                palette: palette,
                apply: applyHotKey
            )
        }
    }

    private var menuSection: some View {
        VStack(spacing: 16) {
            SliderRow(title: "样式半径", value: $appState.menuRadius, range: 112...168, step: 1, suffix: "px", palette: palette)
            SliderRow(title: "中心缓冲区", value: $appState.deadZoneRadius, range: 24...56, step: 1, suffix: "px", palette: palette)
            SliderRow(title: "图标尺寸", value: $appState.itemSize, range: 44...60, step: 1, suffix: "px", palette: palette)
            ToggleRow(title: "显示背景扩散", subtitle: "控制导航中心主题色扩散背景是否显示。", isOn: $appState.isBackgroundVisible, palette: palette)
            SliderRow(title: "背景半径", value: $appState.backgroundRadius, range: 120...260, step: 1, suffix: "px", palette: palette)
                .disabled(!appState.isBackgroundVisible)
                .opacity(appState.isBackgroundVisible ? 1 : 0.45)
            OpacitySliderRow(title: "背景透明度", value: $appState.backgroundOpacity, range: 0.06...0.36, step: 0.01, palette: palette)
                .disabled(!appState.isBackgroundVisible)
                .opacity(appState.isBackgroundVisible ? 1 : 0.45)

            ButtonRow(title: "恢复默认布局", subtitle: "恢复当前设计稿中的默认几何参数。", systemImage: "arrow.counterclockwise", palette: palette) {
                appState.menuRadius = CGFloat(DesignTokens.Menu.radius)
                appState.deadZoneRadius = CGFloat(DesignTokens.Menu.deadZoneRadius)
                appState.itemSize = CGFloat(DesignTokens.Menu.itemSize)
                appState.isBackgroundVisible = DesignTokens.Menu.isBackgroundVisible
                appState.backgroundRadius = CGFloat(DesignTokens.Menu.backgroundRadius)
                appState.backgroundOpacity = CGFloat(DesignTokens.Menu.backgroundOpacity)
                appState.statusMessage = "已恢复样式布局"
            }
        }
    }

    private var themeSection: some View {
        VStack(spacing: 14) {
            Picker("外观模式", selection: themeBinding(\.mode)) {
                ForEach(ThemeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .tint(palette.accent)

            PresetPickerGroup(
                title: "明色主题",
                appearance: .light,
                selection: themeBinding(\.lightPreset),
                customAccent: themeBinding(\.customLightAccent),
                palette: palette
            )

            PresetPickerGroup(
                title: "暗色主题",
                appearance: .dark,
                selection: themeBinding(\.darkPreset),
                customAccent: themeBinding(\.customDarkAccent),
                palette: palette
            )

            ThemePreview(palette: palette)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("菜单项")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Button {
                    menuEditorDraft = MenuItemEditorDraft()
                } label: {
                    Label("添加菜单项", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(palette.accent)
            }

            List {
                ForEach(appState.menuConfig.items) { item in
                    ActionItemRow(
                        item: item,
                        palette: palette,
                        edit: {
                            if item.action.isCustomEditable {
                                menuEditorDraft = MenuItemEditorDraft(item: item)
                            }
                        },
                        delete: {
                            deleteMenuItem(item)
                        }
                    )
                }
                .onMove(perform: moveMenuItems)
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .scrollContentBackground(.hidden)
            .frame(height: min(max(CGFloat(appState.menuConfig.items.count) * 48 + 12, 120), 360))
            .background(palette.row)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var advancedSection: some View {
        VStack(spacing: 14) {
            ButtonRow(title: "打开配置文件", subtitle: "~/Library/Application Support/QuickNav/config.json", systemImage: "doc.text", palette: palette, action: openConfigFile)
            ButtonRow(title: "打开配置目录", subtitle: "Application Support/QuickNav", systemImage: "folder", palette: palette, action: openConfigFolder)
            ButtonRow(title: "重载配置", subtitle: "检查配置文件是否可以正常读取。", systemImage: "arrow.clockwise", palette: palette, action: reloadConfig)
            ButtonRow(title: "打开辅助功能设置", subtitle: "如果全局输入不稳定，可在这里授权。", systemImage: "shield.checkerboard", palette: palette, action: openAccessibilitySettings)
        }
    }

    private func themeBinding<Value>(_ keyPath: WritableKeyPath<ThemeConfig, Value>) -> Binding<Value> {
        Binding(
            get: { appState.themeConfig[keyPath: keyPath] },
            set: { newValue in
                var nextConfig = appState.themeConfig
                nextConfig[keyPath: keyPath] = newValue
                applyTheme(nextConfig)
            }
        )
    }

    private func saveMenuItem(from draft: MenuItemEditorDraft) {
        guard let item = draft.navigationItem else { return }

        var config = appState.menuConfig
        if let editingItemID = draft.editingItemID,
           let index = config.items.firstIndex(where: { $0.id == editingItemID }) {
            config.items[index] = item
        } else {
            config.items.append(item)
        }

        applyMenu(config)
    }

    private func deleteMenuItem(_ item: NavigationItem) {
        guard item.action.isCustomEditable else { return }

        var config = appState.menuConfig
        config.items.removeAll { $0.id == item.id }
        applyMenu(config)
    }

    private func moveMenuItems(from source: IndexSet, to destination: Int) {
        var config = appState.menuConfig
        config.items.move(fromOffsets: source, toOffset: destination)
        applyMenu(config)
    }

}

private enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case menu
    case theme
    case actions
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "通用"
        case .menu: "样式"
        case .theme: "主题"
        case .actions: "菜单项"
        case .advanced: "高级"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .menu: "circle.dotted"
        case .theme: "paintpalette"
        case .actions: "bolt"
        case .advanced: "slider.horizontal.3"
        }
    }

    var description: String {
        switch self {
        case .general: "控制 QuickNav 是否响应全局快捷键，并查看当前启用状态。"
        case .menu: "调整隐藏光标方向选择界面使用的样式参数。"
        case .theme: "配置明色、暗色和跟随系统时使用的主题色。"
        case .actions: "新增、编辑、删除和排序径向菜单项。"
        case .advanced: "打开或重载当前原型使用的本地配置文件。"
        }
    }
}

private struct SettingsNavRow: View {
    let section: SettingsSection
    let isActive: Bool
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: section.systemImage)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 18)

            Text(section.title)
                .font(.system(size: 12, weight: isActive ? .medium : .regular))
        }
        .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isActive ? palette.accent.opacity(0.16) : Color.clear)
        .contentShape(Rectangle())
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct ValueRow: View {
    let title: String
    let value: String
    let systemImage: String
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 18)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textPrimary)

            Spacer()

            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
        }
        .settingsRowBackground(palette: palette)
    }
}

private struct HotKeyRecorderRow: View {
    let currentText: String
    @Binding var isRecording: Bool
    let palette: ThemePalette
    let apply: (HotKeyConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("快捷键", systemImage: "keyboard")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Text(isRecording ? "正在录入..." : currentText)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(isRecording ? palette.accent : palette.textSecondary)
            }

            Text(isRecording ? "按下新的组合键，或按 Esc 取消。" : "点击此处后，直接按下新的快捷键组合。支持 A-Z、0-9。")
                .font(.system(size: 11))
                .foregroundStyle(palette.textMuted)
        }
        .settingsRowBackground(height: 72, palette: palette)
        .overlay(
            Group {
                if isRecording {
                    HotKeyCaptureView(
                        isRecording: $isRecording,
                        onCommit: { config in
                            isRecording = false
                            apply(config)
                        },
                        onCancel: {
                            isRecording = false
                        }
                    )
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            isRecording = true
        }
        .onDisappear {
            isRecording = false
        }
    }
}

private struct HotKeyCaptureView: NSViewRepresentable {
    @Binding var isRecording: Bool
    let onCommit: (HotKeyConfig) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isRecording: $isRecording, onCommit: onCommit, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> CaptureNSView {
        let view = CaptureNSView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: CaptureNSView, context: Context) {
        context.coordinator.isRecording = $isRecording
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
        nsView.coordinator = context.coordinator

        if isRecording {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }

    final class Coordinator {
        var isRecording: Binding<Bool>
        var onCommit: (HotKeyConfig) -> Void
        var onCancel: () -> Void

        init(isRecording: Binding<Bool>, onCommit: @escaping (HotKeyConfig) -> Void, onCancel: @escaping () -> Void) {
            self.isRecording = isRecording
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        @MainActor
        func beginRecording(from view: NSView) {
            isRecording.wrappedValue = true
            view.window?.makeFirstResponder(view)
        }

        func handleKeyDown(_ event: NSEvent) {
            guard isRecording.wrappedValue else { return }

            if event.keyCode == 53 {
                onCancel()
                return
            }

            guard let key = event.charactersIgnoringModifiers?.uppercased().first.map(String.init) else {
                return
            }

            let modifiers = modifiers(from: event.modifierFlags)
            onCommit(HotKeyConfig(key: key, modifiers: modifiers))
        }

        private func modifiers(from flags: NSEvent.ModifierFlags) -> [HotKeyModifier] {
            var modifiers: [HotKeyModifier] = []
            if flags.contains(.command) {
                modifiers.append(.command)
            }
            if flags.contains(.shift) {
                modifiers.append(.shift)
            }
            if flags.contains(.option) {
                modifiers.append(.option)
            }
            if flags.contains(.control) {
                modifiers.append(.control)
            }
            return HotKeyModifier.displayOrder.filter { modifiers.contains($0) }
        }
    }

    final class CaptureNSView: NSView {
        weak var coordinator: Coordinator?

        override var acceptsFirstResponder: Bool { true }

        override func mouseDown(with event: NSEvent) {
            coordinator?.beginRecording(from: self)
        }

        override func keyDown(with event: NSEvent) {
            coordinator?.handleKeyDown(event)
        }
    }
}

private struct PresetPickerGroup: View {
    let title: String
    let appearance: ThemeAppearance
    @Binding var selection: ThemePresetID
    @Binding var customAccent: String
    let palette: ThemePalette

    // SwiftUI 没有 CSS flex-wrap 这个属性；LazyVGrid + adaptive GridItem 是最接近的写法。
    // minimum 类似 flex item 的最小宽度，可用空间变大时系统会自动增加列数，变小时自动换行。
    private let columns = [GridItem(.adaptive(minimum: 58, maximum: 76), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textPrimary)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(ThemePresetID.allCases) { preset in
                    PresetSwatch(
                        preset: preset,
                        appearance: appearance,
                        customAccent: customAccent,
                        isSelected: selection == preset,
                        palette: palette
                    ) {
                        selection = preset
                    }
                }
            }

            if selection == .custom {
                ColorPicker("自定义主题色", selection: customColorBinding)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .settingsRowBackground(height: selection == .custom ? 154 : 124, palette: palette)
    }

    private var customColorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: customAccent) },
            set: { customAccent = $0.hexString }
        )
    }
}

private struct PresetSwatch: View {
    let preset: ThemePresetID
    let appearance: ThemeAppearance
    let customAccent: String
    let isSelected: Bool
    let palette: ThemePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Circle()
                    .fill(ThemePaletteFactory.accentPreview(for: preset, appearance: appearance, customHex: customAccent))
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle()
                            .stroke(isSelected ? palette.textPrimary : palette.border, lineWidth: isSelected ? 2 : 1)
                    )

                Text(preset.title)
                    .font(.system(size: 9, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? palette.textPrimary : palette.textMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

private struct ThemePreview: View {
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("主题预览")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                Text("文字、卡片、选中态")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.accent)
                .frame(width: 42, height: 26)
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.accentText)
                )

            Circle()
                .fill(palette.accent)
                .shadow(color: palette.accentShadow, radius: 8)
                .frame(width: 16, height: 16)
        }
        .settingsRowBackground(height: 58, palette: palette)
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let step: CGFloat
    let suffix: String
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Text("\(Int(value)) \(suffix)")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
            }

            Slider(value: $value, in: range, step: step)
                .tint(palette.accent)
        }
        .settingsRowBackground(height: 64, palette: palette)
    }
}

private struct OpacitySliderRow: View {
    let title: String
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let step: CGFloat
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Text("\(Int(round(value * 100)))%")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
            }

            // SwiftUI Slider 类似 HTML range input；这里把 0...1 的透明度显示为百分比，读起来更直观。
            Slider(value: $value, in: range, step: step)
                .tint(palette.accent)
        }
        .settingsRowBackground(height: 64, palette: palette)
    }
}

private struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)

                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(1)
            }

            Spacer()

            // Toggle 使用 macOS 原生 switch 风格；可以理解成前端里的受控 checkbox。
            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .tint(palette.accent)
                .labelsHidden()
        }
        .settingsRowBackground(height: 58, palette: palette)
    }
}

private struct ButtonRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let palette: ThemePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textPrimary)

                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                }

                Spacer()
            }
            .settingsRowBackground(palette: palette)
        }
        .buttonStyle(.plain)
    }
}

private struct ActionItemRow: View {
    let item: NavigationItem
    let palette: ThemePalette
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textMuted)
                .frame(width: 14)

            NavigationIconView(
                icon: item.icon,
                fallbackSystemImage: item.systemImage,
                size: 15,
                foreground: palette.textSecondary
            )
            .frame(width: 20, height: 20)

            Text(item.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

            Spacer()

            Text(actionLabel)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)

            Button(action: edit) {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .disabled(!item.action.isCustomEditable)
            .opacity(item.action.isCustomEditable ? 1 : 0.35)
            .help("编辑")

            Button(action: delete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .disabled(!item.action.isCustomEditable)
            .opacity(item.action.isCustomEditable ? 1 : 0.35)
            .help("删除")
        }
        .frame(height: 38)
    }

    private var actionLabel: String {
        switch item.action {
        case .settings:
            "设置"
        case .openApp:
            "应用"
        case .openFolder:
            "目录"
        case .openURL:
            "网址"
        case .openURLInBrowser:
            "网址"
        case .reloadConfig:
            "重载"
        }
    }
}

/// 添加/编辑菜单项的表单弹层。它相当于前端里的受控表单组件：内部维护草稿，点击保存后一次性交给父视图写配置。
private struct MenuItemEditorSheet: View {
    private enum Layout {
        static let fieldWidth: CGFloat = 260
        static let contentHeight: CGFloat = 420
    }

    @State private var draft: MenuItemEditorDraft
    @State private var isSymbolPickerPresented = false
    @State private var isFetchingWebsiteIcon = false
    @State private var websiteIconFetchState: WebsiteIconFetchState?

    let palette: ThemePalette
    let onCancel: () -> Void
    let onSave: (MenuItemEditorDraft) -> Void

    init(
        initialDraft: MenuItemEditorDraft,
        palette: ThemePalette,
        onCancel: @escaping () -> Void,
        onSave: @escaping (MenuItemEditorDraft) -> Void
    ) {
        _draft = State(initialValue: initialDraft)
        self.palette = palette
        self.onCancel = onCancel
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(draft.editingItemID == nil ? "添加菜单项" : "编辑菜单项")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)

                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider()
                .overlay(palette.border)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    MenuEditorSection(palette: palette) {
                        MenuEditorRow(title: "类型", palette: palette) {
                            Picker("类型", selection: $draft.kind) {
                                ForEach(MenuItemKind.allCases) { kind in
                                    Text(kind.title).tag(kind)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .tint(palette.accent)
                        }
                    }

                    switch draft.kind {
                    case .app:
                        appFields
                    case .url:
                        urlFields
                    }

                    iconFields
                }
                .padding(22)
            }
            .frame(height: Layout.contentHeight)
            .background(palette.surface)

            Divider()
                .overlay(palette.border)

            HStack {
                Spacer()

                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                    .tint(palette.textSecondary)

                Button(draft.editingItemID == nil ? "添加" : "保存") {
                    onSave(draft)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isValid)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(palette.panel)
        }
        .frame(width: 540)
        .background(palette.panel)
        .sheet(isPresented: $isSymbolPickerPresented) {
            SymbolPickerSheet(
                symbols: MenuItemEditorDraft.defaultSymbols,
                selection: $draft.symbolName,
                palette: palette
            )
        }
        .onChange(of: draft.kind) { _ in
            normalizeCustomIconSourceIfNeeded()
        }
        .onChange(of: draft.appIconSource) { _ in
            normalizeCustomIconSourceIfNeeded()
        }
    }

    private var appFields: some View {
        MenuEditorSection(title: "App", palette: palette) {
            MenuEditorRow(title: "应用", palette: palette) {
                Button {
                    if let app = AppPicker.pickApplication() {
                        draft.applyPickedApp(app)
                    }
                } label: {
                    Label(draft.appName.isEmpty ? "选择 App" : draft.appName, systemImage: "app")
                }
                .buttonStyle(.bordered)
                .tint(palette.accent)
            }

            MenuEditorRow(title: "名称", palette: palette) {
                Picker("名称", selection: $draft.appNameSource) {
                    ForEach(AppNameSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .tint(palette.accent)
            }

            if draft.appNameSource == .custom {
                MenuEditorRow(title: "自定义名称", palette: palette) {
                    TextField("", text: $draft.customTitle, prompt: Text("请输入菜单名称"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: Layout.fieldWidth)
                        .tint(palette.accent)
                }
            }

            MenuEditorRow(title: "图标", palette: palette) {
                Picker("图标", selection: $draft.appIconSource) {
                    ForEach(AppIconSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .tint(palette.accent)
            }
        }
    }

    private var urlFields: some View {
        MenuEditorSection(title: "浏览器地址", palette: palette) {
            MenuEditorRow(title: "名称", palette: palette) {
                TextField("", text: $draft.customTitle, prompt: Text("请输入菜单名称"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: Layout.fieldWidth)
                    .tint(palette.accent)
            }

            MenuEditorRow(title: "URL", palette: palette) {
                TextField("", text: $draft.urlString, prompt: Text("请输入 URL"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: Layout.fieldWidth)
                    .tint(palette.accent)
            }
        }
    }

    private var iconFields: some View {
        Group {
            if draft.kind == .url || draft.appIconSource == .custom {
                MenuEditorSection(title: "自定义图标", palette: palette) {
                    MenuEditorRow(title: "图标来源", palette: palette) {
                        Picker("图标来源", selection: $draft.customIconSource) {
                            ForEach(draft.availableCustomIconSources) { source in
                                Text(source.title).tag(source)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .tint(palette.accent)
                    }

                    if draft.customIconSource == .symbol {
                        MenuEditorRow(title: "系统图标", palette: palette) {
                            Button {
                                isSymbolPickerPresented = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: draft.symbolName)
                                        .frame(width: 18)
                                    Text(draft.symbolName)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(palette.textMuted)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(palette.accent)
                        }
                    }

                    if draft.customIconSource == .uploadedImage {
                        MenuEditorRow(title: "上传图片", palette: palette) {
                            HStack {
                                Button {
                                    if let path = MenuIconFileStore.pickAndSaveCustomIcon() {
                                        draft.customIconPath = path
                                    }
                                } label: {
                                    Label("选择图片", systemImage: "photo")
                                }
                                .buttonStyle(.bordered)
                                .tint(palette.accent)

                                if draft.hasUploadedImageIcon {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(palette.success)
                                }
                            }
                        }
                    }

                    if draft.customIconSource == .websiteIcon {
                        MenuEditorRow(title: "网站图标", palette: palette) {
                            HStack(spacing: 10) {
                                Button {
                                    fetchWebsiteIcon()
                                } label: {
                                    Label(isFetchingWebsiteIcon ? "获取中..." : "获取网站图标", systemImage: "globe")
                                }
                                .buttonStyle(.bordered)
                                .tint(palette.accent)
                                .disabled(isFetchingWebsiteIcon || draft.normalizedURL == nil)

                                if isFetchingWebsiteIcon {
                                    ProgressView()
                                        .controlSize(.small)
                                } else if websiteIconFetchState == .success || draft.hasWebsiteIcon {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(palette.success)
                                } else if websiteIconFetchState == .failure {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red)
                                }
                            }
                        }

                        if let customIconPath = draft.customIconPath,
                           let previewImage = NSImage(contentsOfFile: customIconPath) {
                            MenuEditorRow(title: "预览", palette: palette) {
                                Image(nsImage: previewImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 42, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(palette.border, lineWidth: 1)
                                    )
                            }
                        }
                    }
                }
            }
        }
    }

    private func fetchWebsiteIcon() {
        guard draft.kind == .url, let urlString = draft.normalizedURL else {
            websiteIconFetchState = .failure
            return
        }

        isFetchingWebsiteIcon = true
        websiteIconFetchState = nil

        Task {
            do {
                let iconPath = try await WebsiteIconFetcher.fetchIconPath(for: urlString)
                draft.customIconPath = iconPath
                draft.customIconSource = .websiteIcon
                websiteIconFetchState = .success
            } catch {
                draft.customIconPath = nil
                draft.customIconSource = .websiteIcon
                websiteIconFetchState = .failure
            }
            isFetchingWebsiteIcon = false
        }
    }

    private func normalizeCustomIconSourceIfNeeded() {
        if !draft.availableCustomIconSources.contains(draft.customIconSource) {
            draft.customIconSource = .symbol
        }
        if draft.customIconSource != .websiteIcon {
            websiteIconFetchState = nil
        }
    }
}

/*
 下面两个小组件只负责弹窗表单的容器样式。控件本身仍使用 SwiftUI 原生 TextField、Picker、Button；
 这里统一外层背景、边框、文字色，让弹窗和设置页的自定义设计语言保持一致。
 */
private struct MenuEditorSection<Content: View>: View {
    var title: String?
    let palette: ThemePalette
    @ViewBuilder let content: Content

    init(title: String? = nil, palette: ThemePalette, @ViewBuilder content: () -> Content) {
        self.title = title
        self.palette = palette
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }

            VStack(spacing: 0) {
                content
            }
            .background(palette.row)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

private struct MenuEditorRow<Content: View>: View {
    let title: String
    let palette: ThemePalette
    @ViewBuilder let content: Content

    init(title: String, palette: ThemePalette, @ViewBuilder content: () -> Content) {
        self.title = title
        self.palette = palette
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 14) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 96, alignment: .leading)

            Spacer(minLength: 18)

            content
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.border)
                .frame(height: 1)
                .padding(.leading, 14)
        }
    }
}

/// SF Symbols 图标选择弹窗。下拉菜单在图标数量变多后会过长，这里用分页网格保持可浏览性。
private struct SymbolPickerSheet: View {
    private enum Layout {
        static let pageSize = 24
        static let columns = Array(repeating: GridItem(.fixed(64), spacing: 10), count: 6)
    }

    let symbols: [String]
    @Binding var selection: String
    let palette: ThemePalette

    @Environment(\.dismiss) private var dismiss
    @State private var pageIndex = 0

    private var pageCount: Int {
        max(1, Int(ceil(Double(symbols.count) / Double(Layout.pageSize))))
    }

    private var pageSymbols: [String] {
        let startIndex = pageIndex * Layout.pageSize
        guard symbols.indices.contains(startIndex) else { return [] }
        let endIndex = min(startIndex + Layout.pageSize, symbols.count)
        return Array(symbols[startIndex..<endIndex])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("选择默认图标")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(palette.panel)

            Divider()
                .overlay(palette.border)

            LazyVGrid(columns: Layout.columns, spacing: 10) {
                ForEach(pageSymbols, id: \.self) { symbol in
                    Button {
                        selection = symbol
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: symbol)
                                .font(.system(size: 20, weight: .medium))
                                .frame(height: 24)

                            Text(symbol)
                                .font(.system(size: 9, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .foregroundStyle(selection == symbol ? palette.accentText : palette.textPrimary)
                        .frame(width: 64, height: 58)
                        .background(selection == symbol ? palette.accent : palette.row)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(selection == symbol ? palette.accent.opacity(0.7) : palette.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(palette.surface)

            Divider()
                .overlay(palette.border)

            HStack(spacing: 12) {
                Button {
                    pageIndex = max(0, pageIndex - 1)
                } label: {
                    Label("上一页", systemImage: "chevron.left")
                }
                .disabled(pageIndex == 0)
                .buttonStyle(.bordered)
                .tint(palette.accent)

                Spacer()

                Text("\(pageIndex + 1) / \(pageCount)")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)

                Spacer()

                Button {
                    pageIndex = min(pageCount - 1, pageIndex + 1)
                } label: {
                    Label("下一页", systemImage: "chevron.right")
                }
                .disabled(pageIndex >= pageCount - 1)
                .buttonStyle(.bordered)
                .tint(palette.accent)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(palette.panel)
        }
        .frame(width: 500)
        .background(palette.panel)
        .onAppear {
            if let selectedIndex = symbols.firstIndex(of: selection) {
                pageIndex = selectedIndex / Layout.pageSize
            }
        }
    }
}

/// 菜单项编辑草稿。设置页不直接修改 NavigationItem，而是先把表单字段存在这里，校验通过后再转换为 Core 模型。
private struct MenuItemEditorDraft: Identifiable {
    static let defaultSymbols = [
        "app", "globe", "link", "safari", "star", "bolt", "folder", "doc.text", "calendar", "terminal",
        "house", "magnifyingglass", "gearshape", "person", "message", "envelope", "phone", "video",
        "music.note", "photo", "camera", "book", "bookmark", "tag", "cart", "creditcard",
        "chart.bar", "clock", "bell", "heart", "paperplane", "tray", "archivebox", "externaldrive",
        "cloud", "wifi", "lock", "key", "shield", "wrench.and.screwdriver", "hammer", "paintbrush",
        "pencil", "scissors", "doc.on.doc", "square.and.arrow.up", "arrow.down.circle", "arrow.clockwise",
        "play", "pause", "stop", "sparkles", "wand.and.stars", "location", "map", "pin"
    ]

    // sheet(item:) 需要稳定 id 来标识当前弹层实例；这不是最终菜单项 id。
    let id = UUID()

    // 非 nil 表示正在编辑已有菜单项，保存时用它定位并替换原数组元素。
    var editingItemID: String?

    // 当前表单类型。本期只开放 App 和浏览器地址，脚本动作后续再接入。
    var kind: MenuItemKind = .app

    // 选择 .app 后从 Bundle 读取的默认展示名、bundle identifier 和文件路径。
    var appName = ""
    var appBundleIdentifier: String?
    var appPath: String?

    // App 菜单允许沿用 App 名称/图标，也允许用户改成自定义名称/图标。
    var appNameSource: AppNameSource = .appName
    var appIconSource: AppIconSource = .appIcon

    // 自定义名称字段。URL 菜单总是使用这个名称；App 菜单仅在 appNameSource == .custom 时使用。
    var customTitle = ""

    // URL 文本和自定义图标字段；URL 保存前会补全 https://，执行时始终交给系统默认浏览器。
    var urlString = ""
    var customIconSource: CustomIconSource = .symbol
    var symbolName = "globe"
    var customIconPath: String?

    init() {}

    init(item: NavigationItem) {
        editingItemID = item.id
        customTitle = item.title
        symbolName = item.systemImage

        switch item.icon {
        case let .systemImage(name):
            customIconSource = .symbol
            symbolName = name
        case let .customImage(path):
            customIconSource = path.contains("/Icons/Website/") ? .websiteIcon : .uploadedImage
            customIconPath = path
        case let .appIcon(bundleIdentifier, path):
            appBundleIdentifier = bundleIdentifier
            appPath = path
        }

        switch item.action {
        case let .openApp(bundleIdentifier, fallbackPath):
            kind = .app
            appBundleIdentifier = bundleIdentifier
            appPath = fallbackPath
            appName = fallbackPath.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? item.title
            appNameSource = .custom
            appIconSource = item.icon.isAppIcon ? .appIcon : .custom
        case let .openURLInBrowser(url, _, _):
            kind = .url
            urlString = url
        case let .openURL(url):
            kind = .url
            urlString = url
        default:
            kind = .app
        }
    }

    var isValid: Bool {
        switch kind {
        case .app:
            return appPath != nil && !resolvedTitle.isEmpty && customIconSelectionIsValid
        case .url:
            return !resolvedTitle.isEmpty && normalizedURL != nil && customIconSelectionIsValid
        }
    }

    var navigationItem: NavigationItem? {
        guard isValid else { return nil }

        let itemID = editingItemID ?? "custom-\(UUID().uuidString)"
        switch kind {
        case .app:
            guard let appPath else { return nil }
            let fallbackSystemImage = "app"
            let icon: NavigationIcon = appIconSource == .appIcon
                ? .appIcon(bundleIdentifier: appBundleIdentifier, path: appPath)
                : selectedCustomIcon
            return NavigationItem(
                id: itemID,
                title: resolvedTitle,
                systemImage: fallbackSystemImage,
                icon: icon,
                action: .openApp(bundleIdentifier: appBundleIdentifier ?? "", fallbackPath: appPath)
            )
        case .url:
            guard let normalizedURL else { return nil }
            return NavigationItem(
                id: itemID,
                title: resolvedTitle,
                systemImage: symbolName,
                icon: selectedCustomIcon,
                action: .openURLInBrowser(
                    url: normalizedURL,
                    browserBundleIdentifier: nil,
                    browserPath: nil
                )
            )
        }
    }

    private var resolvedTitle: String {
        switch kind {
        case .app:
            let title = appNameSource == .appName ? appName : customTitle
            return title.trimmingCharacters(in: .whitespacesAndNewlines)
        case .url:
            return customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var normalizedURL: String? {
        var value = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") {
            value = "https://\(value)"
        }
        guard URL(string: value) != nil else { return nil }
        return value
    }

    private var selectedCustomIcon: NavigationIcon {
        if (customIconSource == .uploadedImage || customIconSource == .websiteIcon), let customIconPath {
            return .customImage(customIconPath)
        }
        return .systemImage(symbolName)
    }

    private var customIconSelectionIsValid: Bool {
        guard kind == .url || appIconSource == .custom else {
            return true
        }

        switch customIconSource {
        case .symbol:
            return !symbolName.isEmpty
        case .uploadedImage:
            return customIconPath != nil
        case .websiteIcon:
            return kind == .url
        }
    }

    var availableCustomIconSources: [CustomIconSource] {
        kind == .url ? CustomIconSource.allCases : [.symbol, .uploadedImage]
    }

    var hasUploadedImageIcon: Bool {
        customIconSource == .uploadedImage && customIconPath != nil && !isWebsiteIconPath
    }

    var hasWebsiteIcon: Bool {
        customIconSource == .websiteIcon && customIconPath != nil && isWebsiteIconPath
    }

    private var isWebsiteIconPath: Bool {
        customIconPath?.contains("/Icons/Website/") == true
    }

    mutating func applyPickedApp(_ app: PickedApplication) {
        appName = app.name
        appBundleIdentifier = app.bundleIdentifier
        appPath = app.path
        if customTitle.isEmpty {
            customTitle = app.name
        }
    }

}

/// 用户在“添加菜单项”里选择的动作类型；保留 enum 是为了后续能自然增加脚本动作。
private enum MenuItemKind: String, CaseIterable, Identifiable {
    case app
    case url

    var id: String { rawValue }

    var title: String {
        switch self {
        case .app: "App"
        case .url: "浏览器地址"
        }
    }
}

/// App 菜单名称来源。使用 enum 比 Bool 更易读，也便于 Picker 直接绑定。
private enum AppNameSource: String, CaseIterable, Identifiable {
    case appName
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appName: "使用 App 名称"
        case .custom: "自定义名称"
        }
    }
}

/// App 菜单图标来源。App 图标来自 NSWorkspace，自定义图标来自 SF Symbols 或上传图片。
private enum AppIconSource: String, CaseIterable, Identifiable {
    case appIcon
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appIcon: "使用 App 图标"
        case .custom: "自定义图标"
        }
    }
}

/// 自定义图标来源。系统图标、上传图片和网站图标是互斥选择，避免一个菜单项同时保存多套图标语义。
private enum CustomIconSource: String, CaseIterable, Identifiable {
    case symbol
    case uploadedImage
    case websiteIcon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .symbol: "系统图标"
        case .uploadedImage: "上传图片"
        case .websiteIcon: "获取网站图标"
        }
    }
}

private enum WebsiteIconFetchState {
    case success
    case failure
}

/// NSOpenPanel 选中 .app 后提取出的轻量信息，避免表单层直接依赖 Bundle/URL。
private struct PickedApplication {
    let name: String
    let bundleIdentifier: String?
    let path: String
}

/// 原生 App 选择器封装。使用 NSOpenPanel 是当前最接近系统体验的实现，不自建应用搜索列表。
private enum AppPicker {
    @MainActor
    static func pickApplication() -> PickedApplication? {
        let panel = NSOpenPanel()
        panel.title = "选择 App"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]

        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let bundle = Bundle(url: url)
        let displayName = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let bundleName = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
        return PickedApplication(
            name: displayName ?? bundleName ?? url.deletingPathExtension().lastPathComponent,
            bundleIdentifier: bundle?.bundleIdentifier,
            path: url.path
        )
    }
}

/// 自定义图标文件管理。上传图片会被复制到 Application Support/QuickNav/Icons，配置只保存最终路径。
private enum MenuIconFileStore {
    @MainActor
    static func pickAndSaveCustomIcon() -> String? {
        let panel = NSOpenPanel()
        panel.title = "选择图标图片"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]

        guard panel.runModal() == .OK,
              let url = panel.url,
              let image = NSImage(contentsOf: url),
              let data = squarePNGData(from: image)
        else {
            return nil
        }

        do {
            let directoryURL = try iconDirectoryURL()
            let fileURL = directoryURL.appendingPathComponent("\(UUID().uuidString).png")
            try data.write(to: fileURL, options: .atomic)
            return fileURL.path
        } catch {
            return nil
        }
    }

    private static func iconDirectoryURL() throws -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directoryURL = baseURL.appendingPathComponent("QuickNav", isDirectory: true)
            .appendingPathComponent("Icons", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    /// 上传图标第一版不提供裁剪框，直接按图片中心做 aspect-fill 方形裁剪，和头像上传的基础实现类似。
    private static func squarePNGData(from image: NSImage) -> Data? {
        let outputSize = 256
        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: outputSize,
            pixelsHigh: outputSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: outputSize, height: outputSize).fill()

        let scale = max(CGFloat(outputSize) / max(image.size.width, 1), CGFloat(outputSize) / max(image.size.height, 1))
        let drawSize = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawRect = NSRect(
            x: (CGFloat(outputSize) - drawSize.width) / 2,
            y: (CGFloat(outputSize) - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        return representation.representation(using: .png, properties: [:])
    }
}

private extension NavigationIcon {
    var isAppIcon: Bool {
        if case .appIcon = self {
            return true
        }
        return false
    }
}

private extension NavigationAction {
    var isCustomEditable: Bool {
        switch self {
        case .openApp, .openURLInBrowser:
            return true
        case .settings, .openFolder, .openURL, .reloadConfig:
            return false
        }
    }
}

private extension View {
    func settingsRowBackground(height: CGFloat = 44, palette: ThemePalette) -> some View {
        self
            .padding(.horizontal, 14)
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .background(palette.row)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct WindowAppearanceSync: NSViewRepresentable {
    let mode: ThemeMode

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            nsView.window?.appearance = mode.nsAppearance
        }
    }
}

private extension Color {
    var hexString: String {
        let nsColor = NSColor(self)
        guard let color = nsColor.usingColorSpace(.sRGB) else {
            return "#FF453A"
        }

        let red = Int(round(color.redComponent * 255))
        let green = Int(round(color.greenComponent * 255))
        let blue = Int(round(color.blueComponent * 255))

        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}
