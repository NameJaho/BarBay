// MacStatusLand/MacStatusLand/ViewModels/MenuBarViewModel.swift

import Foundation
import SwiftUI
import AppKit

/// 菜单栏视图模型
@available(macOS 14.0, *)
@Observable
class MenuBarViewModel {
    // MARK: - 状态

    var icons: [IconItem] = []
    var searchText: String = ""
    var isLoading: Bool = false
    var hasPermission: Bool = true

    // MARK: - 全部退出（inline 二次确认 + 进度）

    /// 第一次点 power：进入 inline 确认态（5s 不点则自动取消）
    var confirmingQuitAll: Bool = false
    /// 确认态倒计时：1.0 → 0.0（5s 归零）
    var quitConfirmFraction: Double = 1.0
    private var quitConfirmTask: Task<Void, Never>?

    /// 进度态：forceTerminate 跑中
    var isQuittingAll: Bool = false
    var quitProgressDone: Int = 0
    var quitProgressTotal: Int = 0

    var quitProgressFraction: Double {
        guard quitProgressTotal > 0 else { return 0 }
        return Double(quitProgressDone) / Double(quitProgressTotal)
    }

    var errorMessage: String?
    var showError: Bool = false

    // MARK: - 服务依赖

    private let accessibilityService = AccessibilityService.shared
    private let settingsService = SettingsService.shared
    private var hasPromptedPermissionOnce = false

    // MARK: - 计算属性

    /// 当前隐藏的图标数量（用于底部提示）
    var hiddenCount: Int {
        settingsService.hiddenIcons.count
    }

    /// 所有未被隐藏的图标（实时同步 settingsService，设置页开关/恢复后立即生效）
    var visibleIcons: [IconItem] {
        let hidden = settingsService.hiddenIcons
        let includeSystem = settingsService.showSystemApps
        return icons.filter { icon in
            if hidden.contains(icon.id) { return false }
            if !includeSystem && icon.category == .system { return false }
            return true
        }
    }

    var filteredIcons: [IconItem] {
        let base = visibleIcons
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return base
        }

        return base.filter {
            $0.appName.localizedCaseInsensitiveContains(query) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(query) ||
            ($0.appBundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false) ||
            ($0.subtitle?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var pinnedIcons: [IconItem] {
        let order = settingsService.pinnedIcons
        return filteredIcons
            .filter { $0.isPinned }
            .sorted { lhs, rhs in
                let li = order.firstIndex(of: lhs.id) ?? Int.max
                let ri = order.firstIndex(of: rhs.id) ?? Int.max
                if li != ri { return li < ri }
                return lhs.appName.localizedCompare(rhs.appName) == .orderedAscending
            }
    }

    var unpinnedIcons: [IconItem] {
        filteredIcons.filter { !$0.isPinned }
    }

    // MARK: - 初始化

    init() {}

    // MARK: - 图标发现

    @MainActor
    func discoverIcons() async {
        isLoading = true
        errorMessage = nil
        showError = false

        defer { isLoading = false }

        // 先检测辅助功能权限（仅首次未授权时弹系统引导，避免每次打开重复打扰）
        let shouldPrompt = !hasPromptedPermissionOnce
        let trusted = accessibilityService.checkAccessibilityPermission(prompt: shouldPrompt)
        if !trusted {
            hasPromptedPermissionOnce = true
            hasPermission = false
            showError = true
            errorMessage = "no_permission".localized()
            icons = []
            return
        }

        hasPermission = true
        let showSystem = settingsService.showSystemApps
        let rawIcons = await accessibilityService.discoverStatusBarIcons(
            showSystemApps: showSystem,
            promptIfNeeded: false
        )

        // 统计每个 app 拥有的图标数，用于决定是否展示副标题
        var appIconCounts: [String: Int] = [:]
        for raw in rawIcons {
            let key = raw.appBundleIdentifier ?? raw.appName
            appIconCounts[key, default: 0] += 1
        }

        var usedIDs: Set<String> = []
        var items: [IconItem] = []

        for raw in rawIcons {
            let baseId = raw.identifier ?? raw.displayTitle
            let bundlePart = raw.appBundleIdentifier ?? "unknown"
            var uniqueID = "\(bundlePart)_\(baseId)"
            // 防止同一 app 多个匿名图标产生相同 ID 导致 ForEach 冲突
            if !usedIDs.insert(uniqueID).inserted {
                uniqueID = "\(uniqueID)#\(raw.index)"
                usedIDs.insert(uniqueID)
            }

            let countKey = raw.appBundleIdentifier ?? raw.appName
            let hasMultipleFromSameApp = (appIconCounts[countKey] ?? 0) > 1
            let cleanedSubtitle: String? = {
                guard hasMultipleFromSameApp else { return nil }
                let candidate = raw.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !candidate.isEmpty,
                      candidate.caseInsensitiveCompare(raw.appName) != .orderedSame,
                      !candidate.lowercased().hasPrefix("item-") else {
                    return nil
                }
                return candidate
            }()

            var item = IconItem(
                id: uniqueID,
                appName: raw.appName,
                bundleIdentifier: baseId,
                subtitle: cleanedSubtitle,
                category: IconCategory.classify(bundleIdentifier: bundlePart, appName: raw.appName)
            )

            item.isPinned = settingsService.pinnedIcons.contains(item.id)
            item.isHidden = settingsService.hiddenIcons.contains(item.id)
            item.axElement = raw.element
            item.iconImage = raw.image
            item.appBundleIdentifier = raw.appBundleIdentifier
            item.appPID = raw.appPID

            items.append(item)
        }

        // 最后过滤一遍：排除自身 app
        let ownBundleID = Bundle.main.bundleIdentifier
        items = items.filter { item in
            if let own = ownBundleID, let itemBid = item.appBundleIdentifier, itemBid == own {
                return false
            }
            return true
        }

        sortItems(&items)
        icons = items
    }

    /// 同步设置页对置顶/隐藏状态的变更（无需重新扫描 AX）
    @MainActor
    func syncStateWithSettings() {
        let pinned = Set(settingsService.pinnedIcons)
        let hidden = settingsService.hiddenIcons
        for idx in icons.indices {
            icons[idx].isPinned = pinned.contains(icons[idx].id)
            icons[idx].isHidden = hidden.contains(icons[idx].id)
        }
        sortItems(&icons)
    }

    // MARK: - 图标操作

    func clickIcon(_ icon: IconItem, completion: @escaping (Bool) -> Void) {
        let showSystem = settingsService.showSystemApps
        let targetID = icon.id

        // 优先在后台做一次新鲜查找，防止 AXUIElement 过期，同时不卡顿主线程 UI
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let rawIcons = self.accessibilityService.getSystemStatusBarIcons(
                showSystemApps: showSystem,
                promptIfNeeded: false
            )

            var usedIDs: Set<String> = []
            var matchedRaw: StatusBarIcon?

            for raw in rawIcons {
                let baseId = raw.identifier ?? raw.displayTitle
                let bundlePart = raw.appBundleIdentifier ?? "unknown"
                var uniqueID = "\(bundlePart)_\(baseId)"
                if !usedIDs.insert(uniqueID).inserted {
                    uniqueID = "\(uniqueID)#\(raw.index)"
                    usedIDs.insert(uniqueID)
                }
                if uniqueID == targetID {
                    matchedRaw = raw
                    break
                }
            }

            // 兜底：若新鲜扫描未匹配到（例如 title 动态变化），回退使用已缓存的 axElement
            if matchedRaw == nil, let cachedElement = icon.axElement {
                matchedRaw = StatusBarIcon(
                    index: 0,
                    title: icon.appName,
                    description: icon.subtitle ?? icon.appName,
                    element: cachedElement,
                    identifier: icon.bundleIdentifier,
                    appName: icon.appName,
                    image: icon.iconImage,
                    appBundleIdentifier: icon.appBundleIdentifier,
                    appPID: icon.appPID
                )
            }

            guard let rawToTrigger = matchedRaw else {
                await MainActor.run {
                    self.errorMessage = "click_icon_not_found".localized()
                    completion(false)
                }
                return
            }

            await MainActor.run {
                let isAppleSystem = (rawToTrigger.appBundleIdentifier?.hasPrefix("com.apple.") ?? false)
                if isAppleSystem {
                    // Apple 系统图标（控制中心/Wi-Fi/时钟/输入法等）：
                    // 先关闭 BarBay 弹窗避免焦点冲突，再触发系统菜单（若图标已被分界挤出屏幕则先临时抬起）
                    NotificationCenter.default.post(name: .popoverShouldClose, object: nil)
                    let isPushedOffScreen = self.accessibilityService.isElementPushedOffScreen(rawToTrigger.element)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                        guard let self else { return }
                        let execute = {
                            let success = self.accessibilityService.performAction(rawToTrigger)
                            if success {
                                if let index = self.icons.firstIndex(where: { $0.id == targetID }) {
                                    self.icons[index].lastUsed = Date()
                                }
                            } else {
                                self.errorMessage = "click_failed".localized()
                            }
                            completion(success)
                        }
                        if isPushedOffScreen {
                            PlaceholderService.shared.performTemporaryReveal(action: execute)
                        } else {
                            execute()
                        }
                    }
                } else {
                    PlaceholderService.shared.performTemporaryReveal { [weak self] in
                        guard let self else { return }
                        let success = self.accessibilityService.performAction(rawToTrigger)
                        if success {
                            if let index = self.icons.firstIndex(where: { $0.id == targetID }) {
                                self.icons[index].lastUsed = Date()
                            }
                        } else {
                            self.errorMessage = "click_failed".localized()
                        }
                        completion(success)
                    }
                }
            }
        }
    }

    @MainActor
    func togglePin(_ icon: IconItem) {
        guard let index = icons.firstIndex(where: { $0.id == icon.id }) else { return }
        icons[index].isPinned.toggle()

        if icons[index].isPinned {
            if !settingsService.pinnedIcons.contains(icon.id) {
                settingsService.pinnedIcons.append(icon.id)
            }
            settingsService.recordIconDisplayName(icon.appName, for: icon.id)
        } else {
            settingsService.pinnedIcons.removeAll { $0 == icon.id }
        }

        sortItems(&icons)
    }

    @MainActor
    func hideIcon(_ icon: IconItem) {
        if let index = icons.firstIndex(where: { $0.id == icon.id }) {
            icons[index].isHidden = true
        }
        settingsService.recordIconDisplayName(icon.appName, for: icon.id)
        settingsService.hiddenIcons.insert(icon.id)
    }

    @MainActor
    func restoreIcon(_ id: String) {
        settingsService.unhideIcon(id)
        if let index = icons.firstIndex(where: { $0.id == id }) {
            icons[index].isHidden = false
        }
    }

    // MARK: - 退出应用

    /// 退出单个图标对应的 app
    func quitApp(_ icon: IconItem, force: Bool) {
        let apps = runningApps(for: icon)
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let killable = apps.filter {
            !($0.bundleIdentifier?.hasPrefix("com.apple.") ?? false) &&
            $0.bundleIdentifier != ownBundleID
        }
        guard !killable.isEmpty else { return }

        for app in killable {
            _ = force ? app.forceTerminate() : app.terminate()
        }

        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            await self?.refresh()
        }
    }

    /// 强制退出所有可见的非系统 app
    @discardableResult
    @MainActor
    func forceQuitAll() async -> Int {
        let targets = quitAllTargets
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        guard !targets.isEmpty else { return 0 }

        isQuittingAll = true
        quitProgressDone = 0
        quitProgressTotal = targets.count
        defer {
            isQuittingAll = false
            quitProgressDone = 0
            quitProgressTotal = 0
        }

        var killedCount = 0
        for icon in targets {
            let bid = icon.appBundleIdentifier ?? ""
            let killed = await Task.detached(priority: .userInitiated) {
                let apps = NSRunningApplication
                    .runningApplications(withBundleIdentifier: bid)
                    .filter {
                        !($0.bundleIdentifier?.hasPrefix("com.apple.") ?? false) &&
                        $0.bundleIdentifier != ownBundleID
                    }
                apps.forEach { $0.forceTerminate() }
                return apps.isEmpty ? 0 : 1
            }.value
            killedCount += killed
            quitProgressDone += 1
        }

        try? await Task.sleep(nanoseconds: 900_000_000)
        await refresh()
        return killedCount
    }

    // MARK: - 全部退出 inline 二次确认

    @MainActor
    func requestQuitAll() {
        guard !confirmingQuitAll, !isQuittingAll, !quitAllTargets.isEmpty else { return }
        confirmingQuitAll = true
        quitConfirmFraction = 1.0
        startQuitConfirmCountdown()
    }

    @MainActor
    func confirmQuitAll() {
        guard confirmingQuitAll, !isQuittingAll else { return }
        cancelQuitConfirmCountdown()
        confirmingQuitAll = false
        Task { await forceQuitAll() }
    }

    @MainActor
    func cancelQuitAllConfirm() {
        cancelQuitConfirmCountdown()
        confirmingQuitAll = false
        quitConfirmFraction = 1.0
    }

    @MainActor
    private func startQuitConfirmCountdown() {
        cancelQuitConfirmCountdown()
        let totalTicks = 50
        let intervalNs: UInt64 = 100_000_000
        quitConfirmTask = Task { @MainActor [weak self] in
            for tick in stride(from: totalTicks, through: 1, by: -1) {
                try? await Task.sleep(nanoseconds: intervalNs)
                if Task.isCancelled { return }
                guard let self else { return }
                self.quitConfirmFraction = Double(tick) / Double(totalTicks)
            }
            guard let self else { return }
            self.confirmingQuitAll = false
            self.quitConfirmFraction = 1.0
        }
    }

    @MainActor
    private func cancelQuitConfirmCountdown() {
        quitConfirmTask?.cancel()
        quitConfirmTask = nil
    }

    /// 全部退出的目标集合（按 app bundle ID 去重）
    var quitAllTargets: [IconItem] {
        var seen: Set<String> = []
        var result: [IconItem] = []
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        for icon in visibleIcons {
            let bid = icon.appBundleIdentifier ?? ""
            if bid.isEmpty || bid.hasPrefix("com.apple.") || bid == ownBundleID { continue }
            if seen.insert(bid).inserted {
                result.append(icon)
            }
        }
        return result
    }

    private func runningApps(for icon: IconItem) -> [NSRunningApplication] {
        if let bid = icon.appBundleIdentifier, !bid.isEmpty {
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            if !apps.isEmpty { return apps }
        }
        if let pid = icon.appPID, let app = NSRunningApplication(processIdentifier: pid) {
            return [app]
        }
        return []
    }

    // MARK: - 排序

    private func sortItems(_ list: inout [IconItem]) {
        let pinnedOrder = settingsService.pinnedIcons
        list.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned
            }
            if lhs.isPinned && rhs.isPinned {
                let li = pinnedOrder.firstIndex(of: lhs.id) ?? Int.max
                let ri = pinnedOrder.firstIndex(of: rhs.id) ?? Int.max
                if li != ri { return li < ri }
            }
            return lhs.appName.localizedCompare(rhs.appName) == .orderedAscending
        }
    }

    // MARK: - 刷新

    @MainActor
    func refresh() async {
        await discoverIcons()
    }
}
