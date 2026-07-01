/**
 @SkillID QuickNavNavigationModels
 @Description 定义 QuickNav 径向导航的领域模型，避免 SwiftUI 视图成为菜单数据来源。
 @Capabilities 描述菜单项、动作类型、菜单几何配置，以及默认内置菜单目录。
 @LastUpdatedBy Codex
 */
import Foundation

/// 径向菜单的单个入口。它类似前端菜单配置里的 item：视图只负责渲染，执行器根据 action 做系统调用。
public struct NavigationItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var systemImage: String
    public var icon: NavigationIcon
    public var action: NavigationAction

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case systemImage
        case icon
        case action
    }

    public init(id: String, title: String, systemImage: String, icon: NavigationIcon? = nil, action: NavigationAction) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.icon = icon ?? .systemImage(systemImage)
        self.action = action
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        systemImage = try container.decode(String.self, forKey: .systemImage)
        icon = try container.decodeIfPresent(NavigationIcon.self, forKey: .icon) ?? .systemImage(systemImage)

        // 旧版 config.json 的菜单项没有 action 字段。按 id 回填内置动作，避免架构迁移破坏用户已有配置。
        action = try container.decodeIfPresent(NavigationAction.self, forKey: .action)
            ?? DefaultNavigationCatalog.action(for: id)
            ?? .settings
    }
}

/// 径向菜单分组。它相当于前端侧边栏里的一个分类页签，每个分组内部再按 8 个槽位分页显示。
public struct NavigationGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var items: [NavigationItem]

    public init(id: String = "group-\(UUID().uuidString)", name: String, items: [NavigationItem] = []) {
        self.id = id
        self.name = name
        self.items = items
    }
}

/// 菜单图标来源。systemImage 是 SF Symbols；appIcon 从 .app 读取；customImage 是用户上传后保存的图片路径。
public enum NavigationIcon: Codable, Equatable, Sendable {
    case systemImage(String)
    case appIcon(bundleIdentifier: String?, path: String?)
    case customImage(String)
}

/// 菜单项可执行的动作。这里只描述“要做什么”，具体 NSWorkspace/Process 调用由 AppKit 层执行。
public enum NavigationAction: Codable, Equatable, Sendable {
    case settings
    case openApp(bundleIdentifier: String, fallbackPath: String?)
    case openFolder(String)
    case openURL(String)
    case openURLInBrowser(url: String, browserBundleIdentifier: String?, browserPath: String?)
    case reloadConfig
}

/// 菜单布局配置。后续 JSON 自定义菜单接入时，这个结构会成为配置文件和运行态之间的桥。
public struct QuickNavMenuConfig: Codable, Equatable, Sendable {
    public var radius: Double
    public var deadZoneRadius: Double
    public var itemSize: Double
    public var isBackgroundVisible: Bool
    public var backgroundRadius: Double
    public var backgroundOpacity: Double
    public var groups: [NavigationGroup]

    /// 旧版 QuickNav 是扁平菜单数组。保留这个计算属性是为了让旧调用点和旧测试能逐步迁移到 groups。
    public var items: [NavigationItem] {
        get { groups.flatMap(\.items) }
        set { groups = [NavigationGroup(id: "default", name: "默认", items: newValue)] }
    }

    private enum CodingKeys: String, CodingKey {
        case radius
        case deadZoneRadius
        case itemSize
        case isBackgroundVisible
        case backgroundRadius
        case backgroundOpacity
        case groups
        case items
    }

    public init(
        radius: Double,
        deadZoneRadius: Double,
        itemSize: Double,
        isBackgroundVisible: Bool,
        backgroundRadius: Double,
        backgroundOpacity: Double,
        items: [NavigationItem]
    ) {
        self.init(
            radius: radius,
            deadZoneRadius: deadZoneRadius,
            itemSize: itemSize,
            isBackgroundVisible: isBackgroundVisible,
            backgroundRadius: backgroundRadius,
            backgroundOpacity: backgroundOpacity,
            groups: [NavigationGroup(id: "default", name: "默认", items: items)]
        )
    }

    public init(
        radius: Double,
        deadZoneRadius: Double,
        itemSize: Double,
        isBackgroundVisible: Bool,
        backgroundRadius: Double,
        backgroundOpacity: Double,
        groups: [NavigationGroup]
    ) {
        self.radius = radius
        self.deadZoneRadius = deadZoneRadius
        self.itemSize = itemSize
        self.isBackgroundVisible = isBackgroundVisible
        self.backgroundRadius = backgroundRadius
        self.backgroundOpacity = backgroundOpacity
        self.groups = groups.isEmpty ? [NavigationGroup(id: "default", name: "默认", items: DefaultNavigationCatalog.items)] : groups
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        radius = try container.decodeIfPresent(Double.self, forKey: .radius) ?? DesignTokens.Menu.radius
        deadZoneRadius = try container.decodeIfPresent(Double.self, forKey: .deadZoneRadius) ?? DesignTokens.Menu.deadZoneRadius
        itemSize = try container.decodeIfPresent(Double.self, forKey: .itemSize) ?? DesignTokens.Menu.itemSize
        isBackgroundVisible = try container.decodeIfPresent(Bool.self, forKey: .isBackgroundVisible) ?? DesignTokens.Menu.isBackgroundVisible
        backgroundRadius = try container.decodeIfPresent(Double.self, forKey: .backgroundRadius) ?? DesignTokens.Menu.backgroundRadius
        backgroundOpacity = try container.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? DesignTokens.Menu.backgroundOpacity

        if let decodedGroups = try container.decodeIfPresent([NavigationGroup].self, forKey: .groups),
           !decodedGroups.isEmpty {
            groups = decodedGroups
        } else {
            // 兼容 0.3.x 及更早版本的扁平 items。迁移后运行态只看 groups。
            let decodedItems = try container.decodeIfPresent([NavigationItem].self, forKey: .items)
            let items = decodedItems?.isEmpty == false ? decodedItems ?? DefaultNavigationCatalog.items : DefaultNavigationCatalog.items
            groups = [NavigationGroup(id: "default", name: "默认", items: items)]
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(radius, forKey: .radius)
        try container.encode(deadZoneRadius, forKey: .deadZoneRadius)
        try container.encode(itemSize, forKey: .itemSize)
        try container.encode(isBackgroundVisible, forKey: .isBackgroundVisible)
        try container.encode(backgroundRadius, forKey: .backgroundRadius)
        try container.encode(backgroundOpacity, forKey: .backgroundOpacity)
        try container.encode(groups.isEmpty ? QuickNavMenuConfig.default.groups : groups, forKey: .groups)
    }

    public static let `default` = QuickNavMenuConfig(
        radius: DesignTokens.Menu.radius,
        deadZoneRadius: DesignTokens.Menu.deadZoneRadius,
        itemSize: DesignTokens.Menu.itemSize,
        isBackgroundVisible: DesignTokens.Menu.isBackgroundVisible,
        backgroundRadius: DesignTokens.Menu.backgroundRadius,
        backgroundOpacity: DesignTokens.Menu.backgroundOpacity,
        groups: [NavigationGroup(id: "default", name: "默认", items: DefaultNavigationCatalog.items)]
    )
}

/// 顶层用户配置模型。它集中描述 config.json 的 shape，ConfigManager 只负责读写文件。
public struct QuickNavUserConfig: Codable, Equatable, Sendable {
    public var hotKey: HotKeyConfig
    public var theme: ThemeConfig
    public var menu: QuickNavMenuConfig

    public init(hotKey: HotKeyConfig, theme: ThemeConfig, menu: QuickNavMenuConfig) {
        self.hotKey = hotKey
        self.theme = theme
        self.menu = menu
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hotKey = try container.decodeIfPresent(HotKeyConfig.self, forKey: .hotKey) ?? .default
        theme = try container.decodeIfPresent(ThemeConfig.self, forKey: .theme) ?? .default
        menu = try container.decodeIfPresent(QuickNavMenuConfig.self, forKey: .menu) ?? .default
    }

    public static let `default` = QuickNavUserConfig(
        hotKey: .default,
        theme: .default,
        menu: .default
    )
}

/// 内置菜单目录是默认配置的唯一来源，设置页、径向菜单和配置创建都从这里派生。
public enum DefaultNavigationCatalog {
    public static let items: [NavigationItem] = [
        .init(id: "menu", title: "设置", systemImage: "gearshape", action: .settings)
    ]

    public static func action(for id: String) -> NavigationAction? {
        switch id {
        case "menu":
            .settings
        case "vscode":
            .openApp(bundleIdentifier: "com.microsoft.VSCode", fallbackPath: "/Applications/Visual Studio Code.app")
        case "terminal":
            .openApp(bundleIdentifier: "com.apple.Terminal", fallbackPath: "/System/Applications/Utilities/Terminal.app")
        case "projects":
            .openFolder("~/Documents/code")
        case "docs":
            .openFolder("~/Documents")
        case "figma":
            .openApp(bundleIdentifier: "com.figma.Desktop", fallbackPath: nil)
        case "browser":
            .openURL("https://www.google.com")
        case "downloads":
            .openFolder("~/Downloads")
        case "calendar":
            .openApp(bundleIdentifier: "com.apple.iCal", fallbackPath: "/System/Applications/Calendar.app")
        case "reload":
            .reloadConfig
        default:
            nil
        }
    }
}
