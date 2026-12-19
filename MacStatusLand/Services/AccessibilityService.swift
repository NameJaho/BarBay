import Foundation
import AppKit
import CoreGraphics

class AccessibilityService {
    
    static let shared = AccessibilityService()
    
    private init() {}
    
    // MARK: - Permission Check
    
    /// 静默检查是否已获得辅助功能权限（不弹系统提示框）
    var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    func checkAccessibilityPermission(prompt: Bool = false) -> Bool {
        if !prompt {
            return AXIsProcessTrusted()
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
    
    // MARK: - System Status Bar Access
    
    /// 异步发现状态栏图标（后台线程执行，不阻塞主线程 UI）
    func discoverStatusBarIcons(showSystemApps: Bool? = nil, promptIfNeeded: Bool = false) async -> [StatusBarIcon] {
        let includeSystem = showSystemApps ?? SettingsService.shared.showSystemApps
        return await Task.detached(priority: .userInitiated) {
            self.getSystemStatusBarIcons(showSystemApps: includeSystem, promptIfNeeded: promptIfNeeded)
        }.value
    }
    
    func getSystemStatusBarIcons(showSystemApps: Bool? = nil, promptIfNeeded: Bool = false) -> [StatusBarIcon] {
        guard checkAccessibilityPermission(prompt: promptIfNeeded) else {
            print("❌ Accessibility permission not granted")
            return []
        }

        let includeSystem = showSystemApps ?? SettingsService.shared.showSystemApps
        var allIcons: [StatusBarIcon] = []
        let apps = NSWorkspace.shared.runningApplications
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let ownAppNames: Set<String> = ["BarBay", "MacStatusLand"]

        for app in apps {
            guard let appName = app.localizedName else { continue }

            // 排除自己：PID、bundleID 或名称匹配均跳过
            if app.processIdentifier == ownPID {
                continue
            }
            if let own = ownBundleID, let bundleID = app.bundleIdentifier, bundleID == own {
                continue
            }
            if ownAppNames.contains(appName) {
                continue
            }

            let isAppleSystemApp = (app.bundleIdentifier?.hasPrefix("com.apple.") ?? false)
                || (app.bundleURL?.path.hasPrefix("/System/") ?? false)
            if !includeSystem && isAppleSystemApp {
                continue
            }

            let appIcon = app.icon

            let pid = app.processIdentifier
            let appBundleID = app.bundleIdentifier
            let appRef = AXUIElementCreateApplication(pid)

            // 只获取 AXExtrasMenuBar（状态栏图标）
            var extrasMenuBar: AnyObject?
            let extrasResult = AXUIElementCopyAttributeValue(appRef, "AXExtrasMenuBar" as CFString, &extrasMenuBar)

            guard extrasResult == .success, let extrasElement = extrasMenuBar else {
                continue
            }

            guard CFGetTypeID(extrasElement) == AXUIElementGetTypeID() else {
                print("⚠️ Invalid AXUIElement type for extrasMenuBar")
                continue
            }
            let menuBar = unsafeBitCast(extrasElement, to: AXUIElement.self)
            var icons = extractIcons(from: menuBar, appName: appName, appIcon: appIcon, appBundleID: appBundleID, appPID: pid)

            // Apple 系统进程（如控制中心、输入法）在多显示器下会为每个屏幕镜像一份状态栏项，
            // 按逻辑功能去重并优先保留主屏幕（x >= 0）上的元素，同时赋予精确名称与图标。
            if isAppleSystemApp {
                icons = deduplicateAndEnrichAppleIcons(icons)
            }

            if !icons.isEmpty {
                print("  \(appName): \(icons.count) icons")
                allIcons.append(contentsOf: icons)
            }
        }
        
        print("✅ Total icons found: \(allIcons.count)")
        return allIcons
    }
    
    // MARK: - Private Helpers
    
    private func extractIcons(from menuBar: AXUIElement, appName: String = "", appIcon: NSImage? = nil, appBundleID: String? = nil, appPID: pid_t? = nil) -> [StatusBarIcon] {
        var icons: [StatusBarIcon] = []
        let ownBundleID = Bundle.main.bundleIdentifier
        var children: AnyObject?
        let result = AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &children)

        guard result == .success, let childrenArray = children as? [AXUIElement] else {
            return []
        }

        for (index, child) in childrenArray.enumerated() {
            // 第二层过滤：图标所属 app bundle ID 就是自己也跳过
            if let appBundleID = appBundleID, appBundleID == ownBundleID {
                continue
            }
            if let icon = parseStatusBarIcon(from: child, at: index, appName: appName, appIcon: appIcon, appBundleID: appBundleID, appPID: appPID) {
                // 修复BUG: 原来 hasAppName 总是 true，导致空容器也被直接添加，永远不会去子层找实际图标
                // appName 总是存在，不算作图标自身内容
                let hasTitle = !(icon.title.isEmpty)
                let hasDescription = icon.description != nil && !icon.description!.isEmpty
                let hasIdentifier = icon.identifier != nil && !icon.identifier!.isEmpty

                if hasTitle || hasDescription || hasIdentifier {
                    icons.append(icon)
                } else {
                    // 图标自身没内容 → 说明是容器，检查一层子元素
                    var childChildren: AnyObject?
                    let childResult = AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &childChildren)
                    if childResult == .success, let childChildrenArray = childChildren as? [AXUIElement] {
                        var found = false
                        for (childIndex, grandChild) in childChildrenArray.enumerated() {
                            if let childIcon = parseStatusBarIcon(from: grandChild, at: index * 100 + childIndex, appName: appName, appIcon: appIcon, appBundleID: appBundleID, appPID: appPID) {
                                let childHasTitle = !(childIcon.title.isEmpty)
                                let childHasDesc = childIcon.description != nil && !childIcon.description!.isEmpty
                                let childHasId = childIcon.identifier != nil && !childIcon.identifier!.isEmpty
                                if childHasTitle || childHasDesc || childHasId {
                                    icons.append(childIcon)
                                    found = true
                                    break // 只加第一个找到的有效图标
                                }
                            }
                        }
                        // 如果容器里没找到，保持数量不变兜底加容器
                        if !found {
                            icons.append(icon)
                        }
                    } else {
                        // 没有子元素，加容器兜底
                        icons.append(icon)
                    }
                }
            }
        }

        // 保持输出数量和原顶级孩子一致 → 布局尺寸不变 → popover不会闪
        return icons
    }

    private func parseStatusBarIcon(from element: AXUIElement, at index: Int, appName: String = "", appIcon: NSImage? = nil, appBundleID: String? = nil, appPID: pid_t? = nil) -> StatusBarIcon? {
        var title: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
        let titleString = title as? String
        
        var description: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &description)
        let descriptionString = description as? String
        
        var identifier: AnyObject?
        AXUIElementCopyAttributeValue(element, "AXIdentifier" as CFString, &identifier)
        let identifierString = identifier as? String
        
        var image: NSImage?
        var imageRef: AnyObject?
        let imageResult = AXUIElementCopyAttributeValue(element, "AXImage" as CFString, &imageRef)
        if imageResult == .success, let imageObj = imageRef,
           CFGetTypeID(imageObj) == CGImage.typeID {
            let img = unsafeBitCast(imageObj, to: CGImage.self)
            image = NSImage(cgImage: img, size: NSSize(width: img.width, height: img.height))
        } else if imageResult == .success {
            print("⚠️ Invalid CGImage type for AXImage attribute")
        }
        
        if image == nil {
            image = appIcon
        }
        
        return StatusBarIcon(
            index: index,
            title: titleString ?? "",
            description: descriptionString ?? titleString,
            element: element,
            identifier: identifierString,
            appName: appName,
            image: image,
            appBundleIdentifier: appBundleID,
            appPID: appPID
        )
    }
    
    // MARK: - Apple 系统状态栏图标去重与名称/图标识别

    private func deduplicateAndEnrichAppleIcons(_ rawIcons: [StatusBarIcon]) -> [StatusBarIcon] {
        var bestByKey: [String: (icon: StatusBarIcon, isOnPrimary: Bool)] = [:]
        var orderedKeys: [String] = []

        for raw in rawIcons {
            // 过滤 0 宽/不可见的系统占位元素
            if let size = axElementSize(raw.element), (size.width <= 1 || size.height <= 1) {
                continue
            }

            let resolved = resolveAppleSystemMetadata(for: raw)
            let dedupKey = "\(raw.appBundleIdentifier ?? "apple")::\(resolved.key)"
            let pos = axElementOrigin(raw.element)
            let primaryBounds = NSScreen.screens.first?.frame ?? .zero
            let isOnPrimary: Bool = {
                guard let pos else { return false }
                return pos.x >= 0 && pos.x <= primaryBounds.width
            }()

            let enriched = StatusBarIcon(
                index: raw.index,
                title: raw.title,
                description: raw.description,
                element: raw.element,
                identifier: raw.identifier ?? resolved.key,
                appName: resolved.displayName,
                image: resolved.badgeImage ?? raw.image,
                appBundleIdentifier: raw.appBundleIdentifier,
                appPID: raw.appPID
            )

            if let existing = bestByKey[dedupKey] {
                // 多屏镜像优先保留主屏上的状态项，保证点击命中主屏菜单栏
                if !existing.isOnPrimary && isOnPrimary {
                    bestByKey[dedupKey] = (enriched, true)
                }
            } else {
                orderedKeys.append(dedupKey)
                bestByKey[dedupKey] = (enriched, isOnPrimary)
            }
        }

        return orderedKeys.compactMap { bestByKey[$0]?.icon }
    }

    /// 判断状态栏元素是否被超宽分界占位挤出了所有屏幕的可见横坐标范围
    func isElementPushedOffScreen(_ element: AXUIElement) -> Bool {
        guard let origin = axElementOrigin(element) else { return false }
        let minScreenX = NSScreen.screens.map(\.frame.minX).min() ?? 0
        return origin.x < minScreenX - 40
    }

    private func axElementOrigin(_ element: AXUIElement) -> CGPoint? {
        var posObj: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posObj) == .success,
              let posRef = posObj,
              CFGetTypeID(posRef) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        AXValueGetValue(unsafeBitCast(posRef, to: AXValue.self), .cgPoint, &point)
        return point
    }

    private func axElementSize(_ element: AXUIElement) -> CGSize? {
        var sizeObj: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeObj) == .success,
              let sizeRef = sizeObj,
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        AXValueGetValue(unsafeBitCast(sizeRef, to: AXValue.self), .cgSize, &size)
        return size
    }

    private struct AppleItemMeta {
        let key: String
        let displayName: String
        let badgeImage: NSImage?
    }

    private func resolveAppleSystemMetadata(for icon: StatusBarIcon) -> AppleItemMeta {
        let isZh = SettingsService.shared.appLanguage == "zh"
        let id = (icon.identifier ?? "").lowercased()
        let desc = (icon.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = icon.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundle = (icon.appBundleIdentifier ?? "").lowercased()
        // 仅用元素自身的 identifier / description / title 识别具体系统模块，避免 bundle 名 "com.apple.controlcenter" 吞掉子项
        let itemText = "\(id) \(desc.lowercased()) \(title.lowercased())"

        if bundle.contains("textinput") {
            return AppleItemMeta(
                key: "input_source",
                displayName: isZh ? "输入法" : "Input Sources",
                badgeImage: makeSystemBadgeImage(symbol: "keyboard", tint: .systemTeal)
            )
        }

        let rules: [(match: [String], key: String, zh: String, en: String, symbol: String, color: NSColor)] = [
            (["clock", "时钟", "date and time"], "clock", "时钟与通知", "Clock & Notifications", "clock.fill", .systemBlue),
            (["wifi", "wi-fi", "airport", "无线局域网"], "wifi", "Wi-Fi", "Wi-Fi", "wifi", .systemBlue),
            (["bluetooth", "蓝牙"], "bluetooth", "蓝牙", "Bluetooth", "antenna.radiowaves.left.and.right", .systemBlue),
            (["battery", "电池"], "battery", "电池", "Battery", "battery.100", .systemGreen),
            (["sound", "volume", "声音", "音量"], "sound", "声音", "Sound", "speaker.wave.2.fill", .systemPink),
            (["focus", "donotdisturb", "专注", "勿扰"], "focus", "专注模式", "Focus", "moon.fill", .systemPurple),
            (["spotlight", "聚焦"], "spotlight", "聚焦搜索", "Spotlight", "magnifyingglass", .systemBlue),
            (["siri"], "siri", "Siri", "Siri", "sparkles", .systemPurple),
            (["screenmirroring", "airplay", "屏幕镜像", "隔空播放"], "mirror", "屏幕镜像", "Screen Mirroring", "rectangle.on.rectangle", .systemCyan),
            (["airdrop", "隔空投送"], "airdrop", "隔空投送", "AirDrop", "antenna.radiowaves.left.and.right", .systemBlue),
            (["display", "显示器"], "display", "显示器", "Display", "sun.max.fill", .systemOrange),
            (["nowplaying", "播放中", "正在播放"], "nowplaying", "正在播放", "Now Playing", "play.circle.fill", .systemPink),
            (["timemachine", "时间机器"], "timemachine", "时间机器", "Time Machine", "clock.arrow.circlepath", .systemGreen),
            (["vpn"], "vpn", "VPN", "VPN", "network.badge.shield.half.filled", .systemBlue),
            (["keyboardbrightness", "键盘亮度"], "kb_brightness", "键盘亮度", "Keyboard Brightness", "light.max", .systemOrange),
            (["accessibility", "辅助功能"], "accessibility", "辅助功能", "Accessibility", "accessibility", .systemBlue),
            (["userswitcher", "user", "用户"], "user", "用户切换", "User Switcher", "person.crop.circle.fill", .systemGray),
            (["bentobox", "controlcenter", "控制中心", "control center"], "control_center", "控制中心", "Control Center", "switch.2", .systemIndigo)
        ]

        for rule in rules {
            if rule.match.contains(where: { itemText.contains($0) }) {
                let name = isZh ? rule.zh : rule.en
                return AppleItemMeta(
                    key: rule.key,
                    displayName: name,
                    badgeImage: makeSystemBadgeImage(symbol: rule.symbol, tint: rule.color)
                )
            }
        }

        // 未命中预设表时，优先用 AXDescription / AXTitle 区分，而非全都叫「控制中心」
        let fallbackName: String = {
            if !desc.isEmpty && desc != icon.appName { return desc }
            if !title.isEmpty && title != icon.appName { return title }
            return icon.appName
        }()
        let fallbackKey = !id.isEmpty ? id : "\(fallbackName)#\(icon.index)"
        return AppleItemMeta(
            key: fallbackKey,
            displayName: fallbackName,
            badgeImage: makeSystemBadgeImage(symbol: "menubar.rectangle", tint: .systemGray)
        )
    }

    private func makeSystemBadgeImage(symbol: String, tint: NSColor) -> NSImage {
        let size = NSSize(width: 64, height: 64)
        return NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let insetRect = rect.insetBy(dx: 4, dy: 4)
            let radius = insetRect.width * 0.24
            let path = CGPath(roundedRect: insetRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()

            let topColor = tint.blended(withFraction: 0.18, of: .white) ?? tint
            let bottomColor = tint.blended(withFraction: 0.2, of: .black) ?? tint
            let colors = [topColor.cgColor, bottomColor.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: rect.midX, y: rect.maxY),
                    end: CGPoint(x: rect.midX, y: rect.minY),
                    options: []
                )
            }
            ctx.restoreGState()

            if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let config = NSImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
                let configured = sym.withSymbolConfiguration(config) ?? sym
                let tinted = NSImage(size: configured.size, flipped: false) { symRect in
                    configured.draw(in: symRect)
                    NSColor.white.set()
                    symRect.fill(using: .sourceAtop)
                    return true
                }
                let drawOrigin = NSPoint(
                    x: (rect.width - tinted.size.width) / 2,
                    y: (rect.height - tinted.size.height) / 2
                )
                tinted.draw(at: drawOrigin, from: .zero, operation: .sourceOver, fraction: 1.0)
            }
            return true
        }
    }

    // MARK: - Icon Interaction
    
    func performAction(_ icon: StatusBarIcon) -> Bool {
        let isAppleSystemExtra = (icon.appBundleIdentifier?.hasPrefix("com.apple.") ?? false)

        // 触发原状态栏图标的 AXPress（Apple 系统图标若 press 失败则兜底尝试 AXShowMenu）
        var pressSuccess = false
        let pressResult = AXUIElementPerformAction(
            icon.element,
            kAXPressAction as CFString
        )
        if pressResult == .success {
            pressSuccess = true
            print("✅ Action performed (kAXPressAction) for \(icon.displayTitle)")
        } else if isAppleSystemExtra {
            let menuResult = AXUIElementPerformAction(
                icon.element,
                kAXShowMenuAction as CFString
            )
            if menuResult == .success {
                pressSuccess = true
                print("✅ Action performed (kAXShowMenuAction) for \(icon.displayTitle)")
            }
        }

        // Apple 系统状态栏项（控制中心/Wi-Fi/蓝牙/声音/时钟/输入法等）没有主窗口，
        // 触发完 AXPress 后绝不能再调用 activate / openApplication，否则会把刚弹出的系统面板立刻关掉！
        if isAppleSystemExtra {
            return pressSuccess
        }

        // Always open/bring main application window
        // User expects clicking icon here opens main app, not just menu
        var openSuccess = false

        if let pid = icon.appPID, let app = NSRunningApplication(processIdentifier: pid) {
            // First try activate current process, raises all windows
            if #available(macOS 14.0, *) {
                openSuccess = app.activate(options: [.activateAllWindows])
            } else {
                openSuccess = app.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
            }
            print("👉 Activated app \(icon.appName) pid=\(pid), success=\(openSuccess)")

            // Raise all windows via accessibility
            let appRef = AXUIElementCreateApplication(pid)
            var windows: AnyObject?
            let result = AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute as CFString, &windows)
            var windowCount = 0
            if result == .success, let windowArray = windows as? [AXUIElement] {
                windowCount = windowArray.count
                for window in windowArray {
                    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                }
                print("👉 Raised \(windowCount) windows for \(icon.appName)")
            }

            // 判断是否有"真正的普通窗口"（非菜单/悬浮）
            // AX 里的 windowCount 会把状态栏 popover、隐藏后台窗口都算进去，导致
            // 像 WPS Office Service 这种明明没有主界面却 count=1 的情况不进兜底分支。
            // 用 CGWindowList 过滤 layer=0（普通应用窗口）来更准确判断。
            let hasNormalWindow = appHasNormalWindow(pid: pid)
            print("👉 hasNormalWindow=\(hasNormalWindow) for \(icon.appName)")

            // If no visible normal window, this is probably a helper/login item OR a menu-bar-only app
            if !hasNormalWindow {
                if let app = NSRunningApplication(processIdentifier: pid), let bundleURL = app.bundleURL {
                    let path = bundleURL.path
                    print("👉 No visible window. Trying to open main window from: \(path)")

                    // Helper 场景：路径含 /Library/LoginItems/ 或 /Contents/Library/ → 向上查找主 .app
                    let isHelper = path.contains("/Library/LoginItems/") || path.contains("/Contents/")
                    if isHelper {
                        var components = path.components(separatedBy: "/")
                        if !components.isEmpty { components.removeLast() }
                        while !components.isEmpty && !(components.last?.hasSuffix(".app") ?? false) {
                            components.removeLast()
                        }
                        if let last = components.last, last.hasSuffix(".app") {
                            let mainAppPath = components.joined(separator: "/")
                            if FileManager.default.fileExists(atPath: mainAppPath) {
                                let mainAppURL = URL(fileURLWithPath: mainAppPath)
                                // 用 openApplication 而非 open，触发 default launch，
                                // 对已运行 app（如 Docker）会请求它显示主窗口
                                let config = NSWorkspace.OpenConfiguration()
                                config.activates = true
                                NSWorkspace.shared.openApplication(at: mainAppURL, configuration: config) { _, error in
                                    if let error = error {
                                        print("⚠️ openApplication failed for helper's main app \(mainAppPath): \(error)")
                                    } else {
                                        print("👉 openApplication succeeded for helper's main app \(mainAppPath)")
                                    }
                                }
                                // 补发 reopen Apple Event，模拟双击 Dock 图标语义
                                // openApplication 对已运行 app 只激活不开窗（如 Docker Electron）
                                if let mainApp = runningApp(for: mainAppURL) {
                                    sendReopenEvent(to: mainApp.processIdentifier)
                                }
                                openSuccess = true
                            }
                        }
                    } else {
                        // 菜单栏 app 自身：NSWorkspace.open 请求系统调起主窗口
                        // 使用 openApplication 显式带 activate 语义，效果类似双击 Dock 图标
                        let config = NSWorkspace.OpenConfiguration()
                        config.activates = true
                        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, error in
                            if let error = error {
                                print("⚠️ openApplication failed for \(path): \(error)")
                            } else {
                                print("👉 openApplication succeeded for \(path)")
                            }
                        }
                        // 补发 reopen（rapp）Apple Event，语义 = 双击 Dock 图标
                        sendReopenEvent(to: pid)
                        openSuccess = true
                    }
                }
            }
        }

        // If activation didn't work or no pid, try open by bundleID
        if !openSuccess, let bundleID = icon.appBundleIdentifier {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                // Skip opening login items (they just helpers, not main app) - already handled above
                let path = url.path
                if !path.contains("/Library/LoginItems/") {
                    openSuccess = NSWorkspace.shared.open(url)
                    print("👉 Opened app \(icon.appName) via NSWorkspace, url=\(path), success=\(openSuccess)")
                }
            }
        }

        // If either click or open succeeded, count as success
        let overallSuccess = pressSuccess || openSuccess
        return overallSuccess
    }

    /// 检查指定进程是否有真正的"普通应用窗口"（layer=0）
    /// 用 CGWindowListCopyWindowInfo，过滤：
    /// - kCGWindowLayer == 0（普通窗口层；菜单、Dock、状态栏 popover 等 layer > 0）
    /// - kCGWindowOwnerPID == pid
    /// - 有非零尺寸
    private func appHasNormalWindow(pid: pid_t) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else { continue }
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 0 else { continue }
            if let bounds = info[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? CGFloat, let h = bounds["Height"] as? CGFloat,
               w > 50, h > 50 {
                return true
            }
        }
        return false
    }

    /// 查找 bundleURL 对应的正在运行的 NSRunningApplication
    private func runningApp(for bundleURL: URL) -> NSRunningApplication? {
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL == bundleURL }
    }

    /// 向目标进程发送 reopen (`rapp`) Apple Event，等效双击 Dock 图标
    /// 对 Electron / Chromium 类应用尤为关键：openApplication 只激活不开窗，reopen 才会显示主窗口
    private func sendReopenEvent(to pid: pid_t) {
        var pidVar = pid
        guard let target = NSAppleEventDescriptor(
            descriptorType: typeKernelProcessID,
            bytes: &pidVar,
            length: MemoryLayout.size(ofValue: pidVar)
        ) else {
            print("⚠️ Failed to build target descriptor for reopen pid=\(pid)")
            return
        }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass),
            eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        var reply = AppleEvent()
        var eventCopy = event.aeDesc!.pointee
        let sendResult = AESendMessage(&eventCopy, &reply, AESendMode(kAENoReply), 1)
        if sendResult == noErr {
            print("👉 Sent reopen event to pid=\(pid)")
        } else {
            print("⚠️ Reopen event failed pid=\(pid) OSStatus=\(sendResult)")
        }
        AEDisposeDesc(&reply)
    }
}

// MARK: - Data Model

struct StatusBarIcon: Identifiable {
    let id = UUID()
    let index: Int
    let title: String
    let description: String?
    let element: AXUIElement
    let identifier: String?
    let appName: String
    let image: NSImage?
    /// 拥有此图标的 app 的真实 bundle identifier（用于 terminate 等操作）
    let appBundleIdentifier: String?
    /// 拥有此图标的 app 的 PID（bundle ID 缺失时的兜底）
    let appPID: pid_t?
    
    var displayTitle: String {
        return description ?? title
    }
    
    var sfSymbol: String? {
        guard let id = identifier else { return nil }
        switch id {
        case "com.apple.menuextra.battery": return "battery.100"
        case "com.apple.menuextra.clock": return "clock"
        case "com.apple.menuextra.wifi": return "wifi"
        case "com.apple.menuextra.controlcenter": return "controlcenter"
        case "com.apple.menuextra.bluetooth": return "bluetooth"
        case "com.apple.menuextra.sound": return "speaker.wave.2"
        case "com.apple.menuextra.airport": return "airplayaudio"
        default: return nil
        }
    }
}