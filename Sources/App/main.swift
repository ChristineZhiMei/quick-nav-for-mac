/**
 @SkillID QuickNavAppBootstrap
 @Description 启动 SwiftPM 形态的 macOS 菜单栏应用，并把 AppKit 生命周期交给 AppDelegate 管理。
 @Capabilities 创建 NSApplication 单例、挂载应用代理、设置 accessory 模式隐藏 Dock 图标、进入主事件循环。
 @LastUpdatedBy Codex
 */
import AppKit
import QuickNavAppKit

// SwiftPM 可执行程序入口：手动创建 AppKit 应用循环，而不是依赖 SwiftUI @main。
let app = NSApplication.shared

// AppDelegate 持有菜单栏、全局快捷键和导航浮层控制器，必须在 app.run() 期间保持强引用。
let delegate = AppDelegate()

app.delegate = delegate

// 手动启动的 AppKit 菜单栏应用不会自动获得 SwiftUI App 那套标准菜单。
// NSTextField 的 Command+V / Command+C 等快捷键依赖菜单项把 selector 派发给 first responder；
// 没有 Edit 菜单时输入框可以输入文字，但无法通过系统快捷键粘贴。
let mainMenu = NSMenu()
let appMenuItem = NSMenuItem()
let editMenuItem = NSMenuItem()

mainMenu.addItem(appMenuItem)
mainMenu.addItem(editMenuItem)

let appMenu = NSMenu()
appMenu.addItem(
    NSMenuItem(
        title: "退出 QuickNav",
        action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q"
    )
)
appMenuItem.submenu = appMenu

let editMenu = NSMenu(title: "编辑")
editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
editMenu.addItem(NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z"))
editMenu.addItem(.separator())
editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
editMenu.addItem(NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
editMenuItem.submenu = editMenu
app.mainMenu = mainMenu

// accessory 模式让 QuickNav 只出现在菜单栏，不在 Dock 中显示。
app.setActivationPolicy(.accessory)
app.run()
