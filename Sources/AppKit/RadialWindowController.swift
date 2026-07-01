/**
 @SkillID QuickNavDirectionalNavigator
 @Description 管理按住快捷键后的径向导航窗口、隐藏光标、替代红点、鼠标拖动选择与关闭/重置流程。
 @Capabilities 显示透明浮层、隐藏系统光标、监听鼠标按下/拖动/松开、按图标区域命中菜单项、恢复光标原点、处理多屏坐标转换。
 @LastUpdatedBy Codex
 */
import AppKit
import QuickNavCore
import SwiftUI
import os

// SwiftUI 导航视图的共享状态，由 AppKit 鼠标事件驱动更新。
@MainActor
final class RadialMenuState: ObservableObject {
    // 当前红点真正进入图标命中区的菜单项；nil 表示未选中。
    @Published var selectedItemID: String?

    // 当前菜单分组。它类似前端 tab 的选中索引，垂直滚动只切换这个值。
    @Published var currentGroupIndex = 0

    // 当前分组内的菜单分页。每页最多 8 个，水平滚动只切换页，不旋转圆环。
    @Published var currentPageIndex = 0

    // 分组名称只在打开菜单和切换分组时短暂出现，避免常驻文字干扰径向命中。
    @Published var isGroupNameVisible = false

    // 红点相对导航中心的视觉偏移，y 轴使用 SwiftUI 坐标系。
    @Published var cursorOffset: CGSize = .zero
}

@MainActor
final class RadialWindowController: @unchecked Sendable {
    private let logger = Logger(subsystem: "QuickNav", category: "RadialWindow")

    // 设置页会更新这些菜单几何参数，窗口控制器负责在命中算法中使用同一份值。
    private let appState: AppState

    // 选中项结算后交给 AppDelegate 统一分发到 ActionExecutor。
    private let onSelectItem: @MainActor (NavigationItem) -> Void

    // 透明浮层窗口尺寸需要比图标布局更大一些，给圆形背景模糊扩散预留空间，避免 blur 边缘被裁切。
    private let windowSize = NSSize(width: 520, height: 520)

    // 径向菜单固定为 8 个槽位；最后一页不足 8 个时只渲染实际数量。
    private let pageSize = 8

    // 分组名显示 0.5 秒后自动隐藏。保存 Task 是为了切换很快时取消上一次隐藏计时。
    private var groupNameVisibilityTask: Task<Void, Never>?

    // SwiftUI 视图状态，AppKit 事件只更新这里，不直接操作视图层级。
    private let menuState = RadialMenuState()

    // 承载 RadialMenuView 的透明 floating NSPanel。
    private lazy var panel: EscapeKeyPanel = makePanel()

    // 透明全屏窗口，用于给系统设置空光标并接住鼠标事件，避免导航期的点击/滚动落到其它 App。
    private lazy var cursorCaptureWindow: CursorCaptureWindow = makeCursorCaptureWindow()

    // 导航打开时的 AppKit 屏幕坐标，关闭/取消时真实光标恢复到这里。
    private var originPoint: NSPoint?

    // 用户按下触摸板/鼠标时的起点；只有按下后拖动才移动红点。
    private var dragStartPoint: NSPoint?

    // 本应用窗口内鼠标事件监听 token。
    private var localMouseMonitor: Any?

    // 应用外鼠标事件监听 token；保证菜单栏 accessory 应用也能持续收到拖动事件。
    private var globalMouseMonitor: Any?

    // CGEventTap 是真正能“吞掉”系统鼠标事件的低层拦截器；只在导航打开时临时启用，避免长期影响普通鼠标行为。
    private var mouseEventTap: CFMachPort?

    // Event tap 必须挂到 RunLoop 上才会收到事件；保存 source 用于关闭导航时移除。
    private var mouseEventTapRunLoopSource: CFRunLoopSource?

    // 记录当前是否已经请求隐藏光标，避免 hide/show 调用不平衡。
    private var isCursorHidden = false

    // 光标所在显示器，用于多屏场景下隐藏/恢复正确 display 的系统光标。
    private var cursorDisplayID = CGMainDisplayID()

    init(appState: AppState, onSelectItem: @escaping @MainActor (NavigationItem) -> Void) {
        self.appState = appState
        self.onSelectItem = onSelectItem
    }

    /**
     @name beginNavigation
     @description 快捷键按下时打开导航：记录原点、显示浮层、隐藏系统光标、启动鼠标事件监听。
     @link HotKeyManager.onPress
     */
    func beginNavigation() {
        if panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            return
        }

        let mouseLocation = NSEvent.mouseLocation
        originPoint = mouseLocation
        cursorDisplayID = displayID(for: mouseLocation)
        dragStartPoint = nil
        menuState.selectedItemID = nil
        menuState.currentGroupIndex = min(menuState.currentGroupIndex, max(0, appState.menuConfig.groups.count - 1))
        menuState.currentPageIndex = 0
        menuState.cursorOffset = .zero
        showGroupNameBriefly()

        let frame = frameCentered(on: mouseLocation)

        panel.setFrame(frame, display: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        showCursorCaptureWindow()
        hideCursorIfNeeded()
        keepCursorHidden()
        startMouseTracking()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = DesignTokens.Motion.appearDuration
            panel.animator().alphaValue = 1
        }
    }

    /**
     @name finishNavigation
     @description 结算当前选中项并关闭导航。当前只在选中某个应用后松开鼠标/触摸板时调用。
     @link handleMouseEvent
     */
    func finishNavigation() {
        closeNavigationAndExecuteSelectionIfNeeded()
    }

    /**
     @name cancelNavigation
     @description 快捷键松开或 Escape 时关闭导航，不结算选中项，并恢复真实光标到打开位置。
     @link AppDelegate / EscapeKeyPanel
     */
    func cancelNavigation() {
        closeNavigation(restoreCursorToOrigin: true)
    }

    /**
     @name closeNavigation
     @description 关闭导航的唯一出口，负责停止事件监听、恢复光标、清空 SwiftUI 状态和淡出窗口。
     */
    private func closeNavigation(restoreCursorToOrigin: Bool) {
        guard panel.isVisible else { return }

        stopMouseTracking()
        if restoreCursorToOrigin, let originPoint {
            warpCursor(to: originPoint)
        }
        cursorCaptureWindow.orderOut(nil)
        showCursorIfNeeded()
        originPoint = nil
        dragStartPoint = nil
        groupNameVisibilityTask?.cancel()
        menuState.selectedItemID = nil
        menuState.isGroupNameVisible = false
        menuState.currentPageIndex = 0
        menuState.cursorOffset = .zero

        NSAnimationContext.runAnimationGroup { context in
            context.duration = DesignTokens.Motion.dismissDuration
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                self?.panel.orderOut(nil)
                self?.panel.alphaValue = 1
            }
        }
    }

    /**
     @name makePanel
     @description 创建承载 SwiftUI 导航的透明 NSPanel。窗口保持 floating，以便覆盖普通 app 内容。
     */
    private func makePanel() -> EscapeKeyPanel {
        let panel = EscapeKeyPanel(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.hidesOnDeactivate = false
        panel.onEscape = { [weak self] in
            self?.cancelNavigation()
        }

        let view = RadialMenuView(state: menuState, appState: appState)

        panel.contentView = NSHostingView(rootView: view)
        return panel
    }

    /**
     @name makeCursorCaptureWindow
     @description 创建透明全屏窗口并设置空光标，用于辅助隐藏系统光标。
     */
    private func makeCursorCaptureWindow() -> CursorCaptureWindow {
        let screenFrame = NSScreen.screens.reduce(NSRect.null) { result, screen in
            result.union(screen.frame)
        }

        let window = CursorCaptureWindow(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // screenSaver 层级只在导航期短暂使用，确保透明捕获层盖住普通窗口和全屏 Space，作为 event tap 权限不足时的兜底。
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .transient]
        window.hidesOnDeactivate = false
        window.contentView = CursorCaptureView(frame: screenFrame)
        return window
    }

    /**
     @name showCursorCaptureWindow
     @description 每次打开导航时重新覆盖所有屏幕范围，适配显示器布局变化。
     */
    private func showCursorCaptureWindow() {
        let screenFrame = NSScreen.screens.reduce(NSRect.null) { result, screen in
            result.union(screen.frame)
        }
        cursorCaptureWindow.setFrame(screenFrame, display: false)
        cursorCaptureWindow.orderFront(nil)
    }

    /**
     @name startMouseTracking
     @description 监听鼠标移动、按下、拖动、松开，以及滚轮分页。CGEventTap 负责拦截事件传给其它 App，NSEvent monitor 作为权限不足时的兜底。
     */
    private func startMouseTracking() {
        stopMouseTracking()
        startMouseEventTap()

        let eventMask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDown,
            .leftMouseDragged,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseDragged,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseDragged,
            .otherMouseUp,
            .scrollWheel
        ]

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: eventMask) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseEvent(event)
            }
            return nil
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: eventMask) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseEvent(event)
            }
        }
    }

    /**
     @name stopMouseTracking
     @description 移除 local/global 监听器，防止导航关闭后继续消费鼠标事件。
     */
    private func stopMouseTracking() {
        stopMouseEventTap()

        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }

        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
    }

    /**
     @name startMouseEventTap
     @description 创建导航期专用 CGEventTap。Control-click 会在较早的输入层被解释成右键，使用 HID tap 才能在其它 App 收到右键菜单事件前吞掉它。
     */
    private func startMouseEventTap() {
        let eventMask = MouseTrackingEventKind.cgEventMask
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let eventTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else {
                    return Unmanaged.passUnretained(event)
                }

                let controller = Unmanaged<RadialWindowController>.fromOpaque(userInfo).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    Task { @MainActor in
                        controller.enableMouseEventTapIfNeeded()
                    }
                    return Unmanaged.passUnretained(event)
                }

                guard let kind = MouseTrackingEventKind(cgEventType: type) else {
                    return Unmanaged.passUnretained(event)
                }

                let snapshot = MouseEventSnapshot(
                    typeRawValue: type.rawValue,
                    quartzX: Double(event.location.x),
                    quartzY: Double(event.location.y),
                    scrollDeltaX: event.getDoubleValueField(.scrollWheelEventDeltaAxis2),
                    scrollDeltaY: event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
                )

                Task { @MainActor in
                    controller.handleMouseEventSnapshot(snapshot)
                }

                if kind == .flagsChanged {
                    return Unmanaged.passUnretained(event)
                }

                return nil
            },
            userInfo: userInfo
        ) else {
            logger.error("Failed to create mouse event tap. Accessibility or Input Monitoring permission may be missing.")
            appState.statusMessage = "需要辅助功能权限以拦截系统鼠标菜单"
            return
        }

        guard let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0) else {
            logger.error("Failed to create mouse event tap run loop source.")
            CFMachPortInvalidate(eventTap)
            appState.statusMessage = "鼠标事件拦截器启动失败"
            return
        }

        mouseEventTap = eventTap
        mouseEventTapRunLoopSource = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    /**
     @name stopMouseEventTap
     @description 导航结束时立即释放 event tap，保证普通 Control-click 和右键菜单恢复系统默认行为。
     */
    private func stopMouseEventTap() {
        if let mouseEventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), mouseEventTapRunLoopSource, .commonModes)
            self.mouseEventTapRunLoopSource = nil
        }

        if let mouseEventTap {
            CGEvent.tapEnable(tap: mouseEventTap, enable: false)
            CFMachPortInvalidate(mouseEventTap)
            self.mouseEventTap = nil
        }
    }

    /**
     @name enableMouseEventTapIfNeeded
     @description macOS 可能因超时临时禁用 event tap；导航仍打开时尝试重新启用。
     */
    private func enableMouseEventTapIfNeeded() {
        guard panel.isVisible, let mouseEventTap else { return }
        CGEvent.tapEnable(tap: mouseEventTap, enable: true)
    }

    /**
     @name handleMouseEvent
     @description 将鼠标事件解释为三段交互：按下建立拖动起点，拖动更新红点，松开按是否命中决定关闭或回中心。
     */
    private func handleMouseEvent(_ event: NSEvent) {
        keepCursorHidden()

        switch event.type {
        case .mouseMoved:
            keepCursorHidden()
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            dragStartPoint = NSEvent.mouseLocation
            keepCursorHidden()
            menuState.selectedItemID = nil
            menuState.cursorOffset = .zero
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            updateSelection(for: NSEvent.mouseLocation)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            if menuState.selectedItemID == nil {
                resetNavigationPosition()
            } else {
                closeNavigationAndExecuteSelectionIfNeeded()
            }
        case .scrollWheel:
            handleScroll(using: event)
        default:
            break
        }
    }

    /**
     @name handleMouseEventSnapshot
     @description 处理 CGEventTap 回调里提取出的轻量事件。Quartz 回调线程不能直接操作 SwiftUI state，所以先回到 MainActor 再复用导航逻辑。
     */
    private func handleMouseEventSnapshot(_ snapshot: MouseEventSnapshot) {
        guard panel.isVisible, let kind = MouseTrackingEventKind(typeRawValue: snapshot.typeRawValue) else { return }

        keepCursorHidden()

        switch kind {
        case .flagsChanged:
            keepCursorHidden()
        case .mouseMoved:
            keepCursorHidden()
        case .mouseDown:
            dragStartPoint = appKitPoint(fromQuartzPoint: snapshot.quartzPoint)
            keepCursorHidden()
            menuState.selectedItemID = nil
            menuState.cursorOffset = .zero
        case .mouseDragged:
            updateSelection(for: appKitPoint(fromQuartzPoint: snapshot.quartzPoint))
        case .mouseUp:
            if menuState.selectedItemID == nil {
                resetNavigationPosition()
            } else {
                closeNavigationAndExecuteSelectionIfNeeded()
            }
        case .scrollWheel:
            handleScroll(deltaX: CGFloat(snapshot.scrollDeltaX), deltaY: CGFloat(snapshot.scrollDeltaY))
        }
    }

    /**
     @name handleScroll
     @description 根据滚轮主方向切换分组或分页：垂直轴切分组，水平轴切当前分组内页。
     */
    private func handleScroll(using event: NSEvent) {
        handleScroll(deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY)
    }

    private func handleScroll(deltaX: CGFloat, deltaY: CGFloat) {
        guard deltaX != 0 || deltaY != 0 else { return }

        if abs(deltaX) > abs(deltaY) {
            switchPage(using: deltaX)
        } else {
            switchGroup(using: deltaY)
        }
    }

    /**
     @name switchPage
     @description 水平滚动只切换当前分组内的 8 槽分页；不触发菜单动作。
     */
    private func switchPage(using deltaX: CGFloat) {
        guard deltaX != 0 else { return }

        let pageCount = currentGroupPageCount()
        guard pageCount > 1 else { return }

        // AppKit 中向左滑动通常是负 delta；按“左滑看下一页”的常见分页手感处理。
        let direction = deltaX < 0 ? 1 : -1
        let nextPageIndex = min(max(menuState.currentPageIndex + direction, 0), pageCount - 1)
        guard nextPageIndex != menuState.currentPageIndex else { return }

        menuState.currentPageIndex = nextPageIndex
        resetCursorTrackingAfterNavigationChange()
    }

    /**
     @name switchGroup
     @description 垂直滚动只切换分组，并把当前分组内页码重置到第一页。
     */
    private func switchGroup(using deltaY: CGFloat) {
        guard deltaY != 0 else { return }

        let groupCount = appState.menuConfig.groups.count
        guard groupCount > 1 else { return }

        // 向下滚动进入下一个分组，和上一版“向下进入下一页”的方向保持一致。
        let direction = deltaY < 0 ? 1 : -1
        let nextGroupIndex = min(max(menuState.currentGroupIndex + direction, 0), groupCount - 1)
        guard nextGroupIndex != menuState.currentGroupIndex else { return }

        menuState.currentGroupIndex = nextGroupIndex
        menuState.currentPageIndex = 0
        showGroupNameBriefly()
        resetCursorTrackingAfterNavigationChange()
    }

    private func resetCursorTrackingAfterNavigationChange() {
        menuState.selectedItemID = nil
        menuState.cursorOffset = .zero
        dragStartPoint = nil
        keepCursorHidden()
    }

    private func showGroupNameBriefly() {
        groupNameVisibilityTask?.cancel()
        menuState.isGroupNameVisible = true
        groupNameVisibilityTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            menuState.isGroupNameVisible = false
        }
    }

    /**
     @name updateSelection
     @description 根据拖动位移更新红点位置；红点视觉上限制在半径内，但不 warp 真实光标，避免边界卡死。
     */
    private func updateSelection(for point: NSPoint) {
        guard let dragStartPoint else {
            menuState.selectedItemID = nil
            menuState.cursorOffset = .zero
            return
        }

        let dx = point.x - dragStartPoint.x
        let dy = point.y - dragStartPoint.y
        let distance = hypot(dx, dy)

        if distance > appState.menuRadius {
            let scale = appState.menuRadius / distance
            menuState.cursorOffset = CGSize(
                width: dx * scale,
                height: -(dy * scale)
            )
        } else {
            menuState.cursorOffset = CGSize(width: dx, height: -dy)
        }

        guard distance >= appState.deadZoneRadius else {
            menuState.selectedItemID = nil
            return
        }

        menuState.selectedItemID = selectedItemID(cursorOffset: menuState.cursorOffset)
    }

    /**
     @name selectedItemID
     @description 用红点和图标中心距离做真实命中，只有进入图标区域才选中，避免按角度提前高亮。
     */
    private func selectedItemID(cursorOffset: CGSize) -> String? {
        RadialMenuGeometry.selectedItemIDInFixedSlots(
            cursorOffset: RadialPoint(x: Double(cursorOffset.width), y: Double(cursorOffset.height)),
            items: currentPageItems(),
            slotCount: pageSize,
            radius: Double(appState.menuRadius),
            itemSize: Double(appState.itemSize),
            deadZoneRadius: Double(appState.deadZoneRadius)
        )
    }

    /**
     @name resetNavigationPosition
     @description 未命中时松开触摸板/鼠标不关闭导航，只把红点和真实光标恢复到中心。
     */
    private func resetNavigationPosition() {
        guard let originPoint else { return }
        warpCursor(to: originPoint)
        dragStartPoint = nil
        menuState.selectedItemID = nil
        menuState.cursorOffset = .zero
        keepCursorHidden()
    }

    /**
     @name closeNavigationAndExecuteSelectionIfNeeded
     @description 先关闭导航并恢复鼠标监听/光标，再执行菜单动作。打开浏览器会切换焦点，如果动作先执行，浮层清理可能被打断。
     */
    private func closeNavigationAndExecuteSelectionIfNeeded() {
        guard let selectedItem = currentPageItems().first(where: { $0.id == menuState.selectedItemID }) else {
            closeNavigation(restoreCursorToOrigin: true)
            return
        }

        logger.info("Selected item: \(selectedItem.title, privacy: .public)")
        closeNavigation(restoreCursorToOrigin: true)

        Task { @MainActor in
            onSelectItem(selectedItem)
        }
    }

    private func currentPageItems() -> [NavigationItem] {
        let items = currentGroupItems()
        let startIndex = menuState.currentPageIndex * pageSize
        guard items.indices.contains(startIndex) else {
            return []
        }

        let endIndex = min(startIndex + pageSize, items.count)
        return Array(items[startIndex..<endIndex])
    }

    private func currentGroupItems() -> [NavigationItem] {
        guard appState.menuConfig.groups.indices.contains(menuState.currentGroupIndex) else {
            return []
        }

        return appState.menuConfig.groups[menuState.currentGroupIndex].items
    }

    private func currentGroupPageCount() -> Int {
        max(1, Int(ceil(Double(currentGroupItems().count) / Double(pageSize))))
    }

    /**
     @name hideCursorIfNeeded
     @description 导航开始时隐藏系统光标。NSCursor.hide 和 CGDisplayHideCursor 都需要和 show 成对调用，因此只在状态切换时调用一次。
     */
    private func hideCursorIfNeeded() {
        guard !isCursorHidden else { return }
        NSCursor.hide()
        CGDisplayHideCursor(cursorDisplayID)
        isCursorHidden = true
    }

    /**
     @name keepCursorHidden
     @description 鼠标事件期间反复设置透明光标。macOS 可能在拖动/辅助点击事件后恢复箭头；Quartz hide/show 仍只成对调用一次，避免关闭后光标恢复异常。
     */
    private func keepCursorHidden() {
        hideCursorIfNeeded()
        NSCursor.emptyCursor.set()
    }

    /**
     @name showCursorIfNeeded
     @description 恢复被 QuickNav 隐藏的系统光标。
     */
    private func showCursorIfNeeded() {
        guard isCursorHidden else { return }
        CGDisplayShowCursor(cursorDisplayID)
        NSCursor.unhide()
        isCursorHidden = false
    }

    /**
     @name frameCentered
     @description 计算导航窗口位置，让窗口围绕打开时鼠标点，同时保持在当前屏幕可见区域内。
     */
    private func frameCentered(on point: NSPoint) -> NSRect {
        let screen = NSScreen.screens.first { screen in
            NSMouseInRect(point, screen.frame, false)
        } ?? NSScreen.main

        let visibleFrame = screen?.visibleFrame ?? NSRect(origin: .zero, size: windowSize)
        var origin = NSPoint(
            x: point.x - windowSize.width / 2,
            y: point.y - windowSize.height / 2
        )

        origin.x = min(max(origin.x, visibleFrame.minX + 12), visibleFrame.maxX - windowSize.width - 12)
        origin.y = min(max(origin.y, visibleFrame.minY + 12), visibleFrame.maxY - windowSize.height - 12)

        return NSRect(origin: origin, size: windowSize)
    }

    /**
     @name warpCursor
     @description 将 AppKit 坐标转换为 Quartz 坐标后再移动真实光标，避免 y 轴方向导致大偏移。
     */
    private func warpCursor(to appKitPoint: NSPoint) {
        CGWarpMouseCursorPosition(quartzPoint(from: appKitPoint))
    }

    /**
     @name quartzPoint
     @description AppKit 坐标原点在左下，Quartz display 坐标原点按显示器边界计算；warp 前必须转换。
     */
    private func quartzPoint(from appKitPoint: NSPoint) -> CGPoint {
        guard let screen = screen(for: appKitPoint) else {
            return appKitPoint
        }

        let displayID = displayID(for: screen)
        let displayBounds = CGDisplayBounds(displayID)

        return CGPoint(
            x: displayBounds.minX + (appKitPoint.x - screen.frame.minX),
            y: displayBounds.minY + (screen.frame.maxY - appKitPoint.y)
        )
    }

    /**
     @name appKitPoint
     @description 将 CGEventTap 给出的 Quartz 全局坐标转回 AppKit 坐标，保持和 NSEvent.mouseLocation、窗口定位、命中检测使用同一坐标系。
     */
    private func appKitPoint(fromQuartzPoint quartzPoint: CGPoint) -> NSPoint {
        for screen in NSScreen.screens {
            let displayID = displayID(for: screen)
            let displayBounds = CGDisplayBounds(displayID)

            guard displayBounds.contains(quartzPoint) else { continue }

            return NSPoint(
                x: screen.frame.minX + (quartzPoint.x - displayBounds.minX),
                y: screen.frame.maxY - (quartzPoint.y - displayBounds.minY)
            )
        }

        return NSEvent.mouseLocation
    }

    /**
     @name displayID
     @description 根据 AppKit 点或屏幕解析 CGDirectDisplayID，用于多屏隐藏光标与坐标转换。
     */
    private func displayID(for point: NSPoint) -> CGDirectDisplayID {
        guard let screen = screen(for: point) else {
            return CGMainDisplayID()
        }
        return displayID(for: screen)
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return screenNumber.map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
    }

    private func screen(for point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
    }
}

private struct MouseEventSnapshot: Sendable {
    let typeRawValue: UInt32
    let quartzX: Double
    let quartzY: Double
    let scrollDeltaX: Double
    let scrollDeltaY: Double

    var quartzPoint: CGPoint {
        CGPoint(x: quartzX, y: quartzY)
    }
}

private enum MouseTrackingEventKind: Sendable {
    case flagsChanged
    case mouseMoved
    case mouseDown
    case mouseDragged
    case mouseUp
    case scrollWheel

    init?(cgEventType: CGEventType) {
        self.init(typeRawValue: cgEventType.rawValue)
    }

    init?(typeRawValue: UInt32) {
        switch CGEventType(rawValue: typeRawValue) {
        case .flagsChanged:
            self = .flagsChanged
        case .mouseMoved:
            self = .mouseMoved
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            self = .mouseDown
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            self = .mouseDragged
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            self = .mouseUp
        case .scrollWheel:
            self = .scrollWheel
        default:
            return nil
        }
    }

    static var cgEventMask: CGEventMask {
        [
            CGEventType.flagsChanged,
            CGEventType.mouseMoved,
            CGEventType.leftMouseDown,
            .leftMouseDragged,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseDragged,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseDragged,
            .otherMouseUp,
            .scrollWheel
        ].reduce(CGEventMask(0)) { mask, type in
            mask | (CGEventMask(1) << CGEventMask(type.rawValue))
        }
    }
}

@MainActor
final class EscapeKeyPanel: NSPanel {
    // Escape 关闭导航时的回调，由 RadialWindowController 注入。
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /**
     @name keyDown
     @description 让透明无边框面板也能响应 Escape 关闭导航。
     */
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }

        super.keyDown(with: event)
    }
}

@MainActor
final class CursorCaptureWindow: NSWindow {
}

@MainActor
final class CursorCaptureView: NSView {
    /**
     @name resetCursorRects
     @description 给透明捕获窗口设置 1px 空光标，增强导航期间隐藏系统光标的稳定性。
     */
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: NSCursor.emptyCursor)
    }
}

@MainActor
private extension NSCursor {
    // 透明光标图片用于 cursor rect，避免系统在透明窗口上恢复默认箭头。
    static var emptyCursor: NSCursor {
        let image = NSImage(size: NSSize(width: 1, height: 1))
        return NSCursor(image: image, hotSpot: .zero)
    }
}
