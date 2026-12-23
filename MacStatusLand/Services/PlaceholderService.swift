import Foundation
import AppKit
import SwiftUI
import Combine

/// 自动隐藏 MSL 图标左侧图标的服务
///
/// 参考 Ice（github.com/jordanbaird/Ice）实现：
/// - 创建一个独立的 divider status item
/// - 开启时把 divider 的 length 撑到 10000 → 系统会把它左侧的所有 status item 挤出可见区域
/// - autosaveName 让系统记住用户 ⌘ 拖动放置 divider 的位置
/// - divider 在 MSL 图标左侧（通过 preferredPosition 预设）
///
/// 用户操作流程：
/// 1. 应用启动后，菜单栏出现 divider 图标（<<）
/// 2. 关闭自动隐藏时可见，用户 ⌘ 拖动 divider 到期望位置
/// 3. 开启自动隐藏后，divider 撑到 10000 → 其左侧图标被挤出屏幕
@available(macOS 14.0, *)
class PlaceholderService: NSObject {
    static let shared = PlaceholderService()

    /// autosaveName：让系统持久化用户 ⌘ 拖动后 divider 的位置
    private static let autosaveName = "BarBay.HideDivider"

    /// 撑开挤压左侧图标时使用的宽度（参考 Ice）
    private static let expandedLength: CGFloat = 10_000

    private var dividerItem: NSStatusItem?
    private weak var mainButton: NSStatusBarButton?
    private var cancellables = Set<AnyCancellable>()
    private var hintPopover: NSPopover?

    // 点击菜单栏空白处切换显示/隐藏所需的监听与状态
    private var globalMouseDownMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var pendingEmptyClickLocation: NSPoint?
    private var lastEmptyClickDate: Date = .distantPast
    private var lastEmptyClickLocation: NSPoint = .zero
    private var lastDividerClickDate: Date = .distantPast
    private var lastToggleDate: Date = .distantPast
    private var isTemporarilyRevealing: Bool = false

    private override init() {
        super.init()
        setupObservers()
        setupTerminationObserver()
    }

    private func setupObservers() {
        SettingsService.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.handleSettingChanged()
                self?.updateDividerTooltip()
                self?.syncEmptyClickMonitor()
            }
        }.store(in: &cancellables)
    }

    private func setupTerminationObserver() {
        // 应用退出时清理 divider，避免残留超宽 status item 挤压菜单栏
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stopEmptyClickMonitor()
            if let item = self?.dividerItem {
                item.length = 0
                NSStatusBar.system.removeStatusItem(item)
            }
        }
    }

    /// 由 StatusBarController 在主图标创建后调用
    func startObserving(mainButton: NSStatusBarButton) {
        self.mainButton = mainButton

        createDivider()
        syncEmptyClickMonitor()

        // 启动时延迟应用设置，等菜单栏布局稳定
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.handleSettingChanged()
        }

        // 首次启动引导：避免与主 popover 重叠
        if !SettingsService.shared.hasSeenDividerHint {
            scheduleFirstUseHint()
        }
    }

    private func scheduleFirstUseHint() {
        // 若本次启动主 popover 会自动打开：等它关闭后再弹引导
        // 否则（老用户，无自动 popover）：延迟 2.5s 直接弹
        let willAutoOpenMainPopover = !SettingsService.shared.hasCompletedFirstLaunch
        if willAutoOpenMainPopover {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(mainPopoverDidClose),
                name: NSPopover.didCloseNotification,
                object: nil
            )
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.showFirstUseHint()
            }
        }
    }

    @objc private func mainPopoverDidClose(_ note: Notification) {
        // 只在首次未显示过引导时响应，且忽略自己的 hintPopover
        guard !SettingsService.shared.hasSeenDividerHint else {
            NotificationCenter.default.removeObserver(self, name: NSPopover.didCloseNotification, object: nil)
            return
        }
        if let closed = note.object as? NSPopover, closed === hintPopover {
            return
        }
        NotificationCenter.default.removeObserver(self, name: NSPopover.didCloseNotification, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.showFirstUseHint()
        }
    }

    private func createDivider() {
        guard dividerItem == nil else { return }

        // preferredPosition 越大越靠左。首次启动时预设为 800（大于典型主图标的 ~462），
        // 让 divider 一开始出现在 MSL 图标左侧
        let posKey = "NSStatusItem Preferred Position \(Self.autosaveName)"
        if UserDefaults.standard.object(forKey: posKey) == nil {
            UserDefaults.standard.set(800, forKey: posKey)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = Self.autosaveName
        item.isVisible = true

        if let button = item.button {
            let image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle hide left icons")
            image?.isTemplate = true
            button.image = image
            button.action = #selector(dividerClicked)
            button.target = self
        }

        dividerItem = item
        updateDividerTooltip()
    }

    /// 点击 divider 或展开态的菜单栏空白区 → 切换显示/隐藏（带 180ms 防抖，并遵循单击/双击配置）
    @objc private func dividerClicked() {
        // 按住 ⌘ 拖动分界图标时不触发切换
        if let flags = NSApp.currentEvent?.modifierFlags,
           !flags.intersection([.command, .option, .control, .shift]).isEmpty {
            return
        }

        let settings = SettingsService.shared
        // 处于隐藏态时，divider 撑开为 10000pt 充当菜单栏空白区：若用户设为「双击切换」，这里也要求双击
        if settings.autoHideLeftIcons && settings.clickEmptyMenuBarToToggle && settings.emptyMenuBarClickMode == "double" {
            let now = Date()
            let clickCount = NSApp.currentEvent?.clickCount ?? 1
            let isDouble = clickCount >= 2 || now.timeIntervalSince(lastDividerClickDate) <= NSEvent.doubleClickInterval
            if isDouble {
                lastDividerClickDate = .distantPast
                toggleHideWithDebounce()
            } else {
                lastDividerClickDate = now
            }
            return
        }

        toggleHideWithDebounce()
    }

    private func toggleHideWithDebounce() {
        let now = Date()
        guard now.timeIntervalSince(lastToggleDate) > 0.18 else { return }
        lastToggleDate = now
        SettingsService.shared.autoHideLeftIcons.toggle()
    }

    // MARK: - 点击菜单栏空白处切换显示/隐藏

    private func syncEmptyClickMonitor() {
        if SettingsService.shared.clickEmptyMenuBarToToggle {
            startEmptyClickMonitor()
        } else {
            stopEmptyClickMonitor()
        }
    }

    private func startEmptyClickMonitor() {
        guard globalMouseDownMonitor == nil, globalMouseUpMonitor == nil else { return }

        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.handleGlobalMouseDown(event)
        }

        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.handleGlobalMouseUp(event)
        }
    }

    private func stopEmptyClickMonitor() {
        if let down = globalMouseDownMonitor {
            NSEvent.removeMonitor(down)
            globalMouseDownMonitor = nil
        }
        if let up = globalMouseUpMonitor {
            NSEvent.removeMonitor(up)
            globalMouseUpMonitor = nil
        }
        pendingEmptyClickLocation = nil
    }

    private func handleGlobalMouseDown(_ event: NSEvent) {
        pendingEmptyClickLocation = nil

        guard SettingsService.shared.clickEmptyMenuBarToToggle else { return }
        guard !isTemporarilyRevealing else { return }

        // 忽略带修饰键的点击（如 ⌘ 拖动状态栏图标）
        let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        guard event.modifierFlags.intersection(relevantModifiers).isEmpty else { return }

        let mouseLocation = NSEvent.mouseLocation
        guard isPointInEmptyMenuBarArea(mouseLocation) else { return }

        pendingEmptyClickLocation = mouseLocation
    }

    private func handleGlobalMouseUp(_ event: NSEvent) {
        guard let downLocation = pendingEmptyClickLocation else { return }
        pendingEmptyClickLocation = nil

        guard SettingsService.shared.clickEmptyMenuBarToToggle else { return }

        let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        guard event.modifierFlags.intersection(relevantModifiers).isEmpty else { return }

        let upLocation = NSEvent.mouseLocation
        let distance = hypot(upLocation.x - downLocation.x, upLocation.y - downLocation.y)
        // 超过 5pt 视为拖拽操作，不切换隐藏状态
        guard distance <= 5.0 else { return }

        if SettingsService.shared.emptyMenuBarClickMode == "double" {
            let now = Date()
            let withinInterval = now.timeIntervalSince(lastEmptyClickDate) <= NSEvent.doubleClickInterval
            let withinDistance = hypot(upLocation.x - lastEmptyClickLocation.x, upLocation.y - lastEmptyClickLocation.y) <= 8.0
            let isDoubleClick = event.clickCount >= 2 || (withinInterval && withinDistance)

            if isDoubleClick {
                lastEmptyClickDate = .distantPast
                DispatchQueue.main.async { [weak self] in
                    self?.toggleHideWithDebounce()
                }
            } else {
                lastEmptyClickDate = now
                lastEmptyClickLocation = upLocation
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.toggleHideWithDebounce()
            }
        }
    }

    /// 判断屏幕坐标点（AppKit 左下原点）是否位于菜单栏的真正空白区域
    private func isPointInEmptyMenuBarArea(_ mouseLocation: NSPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) else {
            return false
        }

        // 1. 检查是否位于该屏幕顶部菜单栏高度带内
        let topInset = screen.frame.maxY - screen.visibleFrame.maxY
        let barHeight = topInset > 0 ? topInset : NSStatusBar.system.thickness
        guard mouseLocation.y >= screen.frame.maxY - barHeight,
              mouseLocation.y <= screen.frame.maxY else {
            return false
        }

        // 2. 刘海屏检查：若存在 auxiliaryTopLeftArea / auxiliaryTopRightArea，需位于有效菜单栏区域内（跳过物理刘海区）
        if let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea {
            if !leftArea.contains(mouseLocation) && !rightArea.contains(mouseLocation) {
                return false
            }
        }

        // 3. 若当前应用自身 Popover 处于展开状态，点击空白处只用于关闭 Popover，不误触切换
        if hasOwnOpenPopover() {
            return false
        }

        // 转换到 CoreGraphics 坐标（主屏幕左上角为原点，兼容多显示器）
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return false }
        let cgPoint = CGPoint(x: mouseLocation.x, y: primaryHeight - mouseLocation.y)

        // 4. 检查 Window Server 窗口列表：
        //    - layer 101 (popUpMenu)：若有下拉菜单展开，此次点击用于收起菜单，不切换
        //    - layer 25 (statusWindow)：若命中任意状态栏图标（除自身展开的 10000pt 分界占位外），不切换
        if isPointOverStatusItemOrOpenMenu(cgPoint: cgPoint) {
            return false
        }

        // 5. 检查是否命中前台应用左侧菜单栏项（Apple / 文件 / 编辑 / 视图 / 帮助等）
        if isPointOverFrontmostAppMenuBarItem(cgPoint: cgPoint, screen: screen) {
            return false
        }

        return true
    }

    private func hasOwnOpenPopover() -> Bool {
        for window in NSApp.windows where window.isVisible {
            let className = NSStringFromClass(type(of: window))
            if className.contains("Popover") {
                return true
            }
        }
        return false
    }

    private func isPointOverStatusItemOrOpenMenu(cgPoint: CGPoint) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))       // 25
        let popupMenuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow)) // 101
        let ownPID = ProcessInfo.processInfo.processIdentifier

        for info in windowList {
            let layer = info[kCGWindowLayer as String] as? Int ?? 0

            // 有展开的系统/应用下拉菜单
            if layer == popupMenuLayer {
                return true
            }

            guard layer == statusLayer else { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let x = boundsDict["X"] as? CGFloat,
                  let y = boundsDict["Y"] as? CGFloat,
                  let w = boundsDict["Width"] as? CGFloat,
                  let h = boundsDict["Height"] as? CGFloat else {
                continue
            }

            // 自身展开的超宽 divider（10,000pt）本身就是菜单栏空白区，跳过排除
            let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t ?? 0
            if ownerPID == ownPID && w > 500 {
                continue
            }

            let rect = CGRect(x: x, y: y, width: w, height: h)
            if rect.contains(cgPoint) {
                return true
            }
        }
        return false
    }

    private func isPointOverFrontmostAppMenuBarItem(cgPoint: CGPoint, screen: NSScreen) -> Bool {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return false
        }

        // 未授权辅助功能时，左侧 360pt 视为保守菜单保护区
        guard AccessibilityService.shared.isAccessibilityTrusted else {
            return (cgPoint.x - screen.frame.minX) < 360
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var menuBarObj: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarObj) == .success,
              let menuBarRef = menuBarObj,
              CFGetTypeID(menuBarRef) == AXUIElementGetTypeID() else {
            return false
        }
        let menuBar = unsafeBitCast(menuBarRef, to: AXUIElement.self)

        var childrenObj: AnyObject?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenObj) == .success,
              let children = childrenObj as? [AXUIElement] else {
            return false
        }

        for child in children {
            var posObj: AnyObject?
            var sizeObj: AnyObject?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posObj) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeObj) == .success,
                  let posRef = posObj,
                  let sizeRef = sizeObj,
                  CFGetTypeID(posRef) == AXValueGetTypeID(),
                  CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
                continue
            }

            var origin = CGPoint.zero
            var size = CGSize.zero
            AXValueGetValue(unsafeBitCast(posRef, to: AXValue.self), .cgPoint, &origin)
            AXValueGetValue(unsafeBitCast(sizeRef, to: AXValue.self), .cgSize, &size)

            // 预留 4pt 边缘安全缓冲，防止点到菜单文字边缘误触
            let itemRect = CGRect(origin: origin, size: size).insetBy(dx: -4, dy: -2)
            if itemRect.contains(cgPoint) {
                return true
            }
        }
        return false
    }

    // MARK: - 临时抬起

    /// 若当前处于隐藏状态，临时收起 divider 让菜单栏图标全部可见，执行 action，然后恢复
    /// - 用途：点击一个原本被挤出屏幕的 app 图标时，先"抬起"隐藏帷幕让 AXPress 能命中真实位置
    /// - 若当前未开启隐藏，直接同步执行 action，不做任何抬起
    func performTemporaryReveal(action: @escaping () -> Void) {
        guard let item = dividerItem, SettingsService.shared.autoHideLeftIcons else {
            action()
            return
        }
        // 记住原长度并收起
        isTemporarilyRevealing = true
        let originalLength = item.length
        item.length = NSStatusItem.squareLength

        // 等菜单栏布局稳定后触发 action
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            action()
            // 兜底：action 完成后延迟恢复隐藏；popover-only app 的 popover 需要用户点外部关闭，
            // 若立刻恢复 length 会瞬间把 popover 挤走。等 1.5s 让 popover 显示稳定
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.isTemporarilyRevealing = false
                // 用户可能在此期间自己切换了隐藏状态；仅当仍应隐藏时才恢复长度
                if SettingsService.shared.autoHideLeftIcons {
                    item.length = originalLength
                }
            }
        }
    }

    private func handleSettingChanged() {
        let enabled = SettingsService.shared.autoHideLeftIcons
        guard let item = dividerItem else { return }

        if enabled {
            // 防自藏校验：如果分界图标在主图标右侧，先修正分界位置再折叠，避免把 BarBay 主图标一起隐藏
            if isMainIconLeftOfDivider() {
                repositionDividerLeftOfMainIcon()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.applyExpandedDividerSafely()
                }
                return
            }
            applyExpandedDividerSafely()
        } else {
            // 恢复正常宽度，用户可看到 << 图标并 ⌘ 拖动调整位置
            item.length = NSStatusItem.squareLength
        }
    }

    /// 供重复打开应用等场景调用：若主图标被意外推到屏幕外，立即恢复可见
    func ensureMainIconVisible() {
        if !isMainIconOnScreen() {
            dividerItem?.length = NSStatusItem.squareLength
            if SettingsService.shared.autoHideLeftIcons {
                SettingsService.shared.autoHideLeftIcons = false
            }
            repositionDividerLeftOfMainIcon()
        }
    }

    private func applyExpandedDividerSafely() {
        guard SettingsService.shared.autoHideLeftIcons, let item = dividerItem else { return }
        item.length = Self.expandedLength

        // 撑开后再次确认主图标仍在屏幕上；若仍被挤出屏幕则立刻撤销并修正顺序
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self, SettingsService.shared.autoHideLeftIcons else { return }
            if !self.isMainIconOnScreen() {
                self.dividerItem?.length = NSStatusItem.squareLength
                self.repositionDividerLeftOfMainIcon()
            }
        }
    }

    /// 判断主图标当前是否在任一屏幕的可见范围内
    private func isMainIconOnScreen() -> Bool {
        guard let window = mainButton?.window else { return true }
        let frame = window.frame
        guard frame.width > 0 else { return false }
        return NSScreen.screens.contains { screen in
            frame.maxX > screen.frame.minX + 1 && frame.minX < screen.frame.maxX - 1
        }
    }

    /// 判断主图标是否位于分界图标左侧（会导致开启隐藏时把自己藏掉）
    private func isMainIconLeftOfDivider() -> Bool {
        guard let mainFrame = mainButton?.window?.frame,
              let dividerFrame = dividerItem?.button?.window?.frame,
              mainFrame.width > 0, dividerFrame.width > 0 else {
            return false
        }
        // 在同一块屏幕上，主图标的 X 小于分界图标的 X，说明主图标在分界左侧
        return mainFrame.midX < dividerFrame.midX
    }

    /// 将分界图标重置到主图标左侧（preferredPosition 表示距菜单栏右边缘的距离，数值越大越靠左）
    private func repositionDividerLeftOfMainIcon() {
        let mainPosKey = "NSStatusItem Preferred Position \(StatusBarController.mainIconAutosaveName)"
        let dividerPosKey = "NSStatusItem Preferred Position \(Self.autosaveName)"

        var mainPos = UserDefaults.standard.object(forKey: mainPosKey) as? Double ?? 160
        if let mainWindow = mainButton?.window,
           let screen = mainWindow.screen ?? NSScreen.main {
            let actualOffsetFromRight = Double(screen.frame.maxX - mainWindow.frame.minX)
            if actualOffsetFromRight > 0 && actualOffsetFromRight < Double(screen.frame.width) {
                mainPos = max(mainPos, actualOffsetFromRight)
            }
        }

        let safeDividerPos = mainPos + 40
        UserDefaults.standard.set(safeDividerPos, forKey: dividerPosKey)

        if let existing = dividerItem {
            existing.length = 0
            NSStatusBar.system.removeStatusItem(existing)
            dividerItem = nil
        }
        createDivider()
    }

    private func updateDividerTooltip() {
        guard let button = dividerItem?.button else { return }
        let settings = SettingsService.shared
        if settings.autoHideLeftIcons {
            let key = (settings.clickEmptyMenuBarToToggle && settings.emptyMenuBarClickMode == "double")
                ? "divider_icon_tooltip_active_double"
                : "divider_icon_tooltip_active"
            button.toolTip = key.localized()
        } else {
            button.toolTip = "divider_icon_tooltip".localized()
        }
    }

    // MARK: - 首次使用引导

    /// 在 divider 图标下方弹出小 popover，说明其用途
    private func showFirstUseHint() {
        guard let button = dividerItem?.button else { return }
        guard hintPopover == nil else { return }

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 316, height: 224)

        let host = NSHostingController(rootView: DividerHintView(onDismiss: { [weak self] in
            self?.dismissHint()
        }))
        popover.contentViewController = host

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        hintPopover = popover

        SettingsService.shared.hasSeenDividerHint = true

        // 兜底：12 秒后自动关闭
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
            self?.dismissHint()
        }
    }

    private func dismissHint() {
        hintPopover?.performClose(nil)
        hintPopover = nil
    }

    deinit {
        stopEmptyClickMonitor()
        if let item = dividerItem {
            NSStatusBar.system.removeStatusItem(item)
        }
        cancellables.removeAll()
    }
}

/// 首次使用引导 popover 内容
@available(macOS 14.0, *)
private struct DividerHintView: View {
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.purple.opacity(0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.purple)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("divider_hint_title".localized())
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("divider_hint_subtitle".localized())
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            // 迷你菜单栏顺序示意
            HStack(spacing: 6) {
                Text("•••")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                            .foregroundStyle(.secondary.opacity(0.35))
                    )
                Image(systemName: "arrow.left")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.purple.opacity(0.75))
                Image(systemName: "sidebar.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.purple)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.purple.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                BarBayStatusGlyph(width: 19, height: 11)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Spacer()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Text("divider_hint_body".localized())
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(action: onDismiss) {
                    Text("divider_hint_dismiss".localized())
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 316, alignment: .leading)
    }
}
