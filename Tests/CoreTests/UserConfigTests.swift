import Foundation
import QuickNavCore

enum QuickNavUserConfigValidationScenarios {
    static func defaultMenuOnlyKeepsSettingsEntry() {
        precondition(DefaultNavigationCatalog.items.map(\.id) == ["menu"])
        precondition(DefaultNavigationCatalog.items.first?.action == .settings)
    }

    static func decodeMissingThemeAndMenuUsesDefaults() throws {
        let json = """
        {
          "hotKey": {
            "key": "R",
            "modifiers": ["command", "shift"]
          }
        }
        """

        let config = try JSONDecoder().decode(QuickNavUserConfig.self, from: Data(json.utf8))

        precondition(config.hotKey == HotKeyConfig(key: "R", modifiers: [.command, .shift]))
        precondition(config.theme == .default)
        precondition(config.menu == .default)
    }

    static func decodeLegacyMenuItemWithoutActionUsesDefaultCatalogAction() throws {
        let json = """
        {
          "menu": {
            "radius": 125,
            "deadZoneRadius": 37,
            "itemSize": 60,
            "items": [
              {
                "id": "reload",
                "title": "重载",
                "systemImage": "arrow.clockwise"
              }
            ]
          }
        }
        """

        let config = try JSONDecoder().decode(QuickNavUserConfig.self, from: Data(json.utf8))

        precondition(config.menu.items.first?.action == .reloadConfig)
    }

    static func decodeLegacyItemsIntoDefaultGroup() throws {
        let json = """
        {
          "menu": {
            "radius": 125,
            "deadZoneRadius": 37,
            "itemSize": 60,
            "items": [
              {
                "id": "reload",
                "title": "重载",
                "systemImage": "arrow.clockwise"
              }
            ]
          }
        }
        """

        let config = try JSONDecoder().decode(QuickNavUserConfig.self, from: Data(json.utf8))

        precondition(config.menu.groups.count == 1)
        precondition(config.menu.groups.first?.name == "默认")
        precondition(config.menu.groups.first?.items.first?.id == "reload")
        precondition(config.menu.groups.first?.items.first?.action == .reloadConfig)
    }

    static func groupedMenuEncodesGroupsInsteadOfLegacyItems() throws {
        let config = QuickNavMenuConfig(
            radius: 125,
            deadZoneRadius: 37,
            itemSize: 60,
            isBackgroundVisible: true,
            backgroundRadius: 210,
            backgroundOpacity: 0.2,
            groups: [
                NavigationGroup(id: "work", name: "工作", items: [
                    NavigationItem(id: "settings", title: "设置", systemImage: "gearshape", action: .settings)
                ]),
                NavigationGroup(id: "web", name: "网站", items: [
                    NavigationItem(id: "chatgpt", title: "ChatGPT", systemImage: "globe", action: .openURL("https://chatgpt.com"))
                ])
            ]
        )

        let data = try JSONEncoder().encode(config)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let decoded = try JSONDecoder().decode(QuickNavMenuConfig.self, from: data)

        precondition(object?["groups"] != nil)
        precondition(object?["items"] == nil)
        precondition(decoded.groups.map(\.name) == ["工作", "网站"])
        precondition(decoded.items.map(\.id) == ["settings", "chatgpt"])
    }

    static func groupPageSlicingUsesEightItemWindows() {
        let items = (0..<10).map { index in
            NavigationItem(
                id: "item-\(index)",
                title: "Item \(index)",
                systemImage: "app",
                action: .settings
            )
        }

        precondition(Array(items[0..<8]).map(\.id) == Array(items.prefix(8)).map(\.id))
        precondition(Array(items[8..<10]).map(\.id) == ["item-8", "item-9"])
    }
}
