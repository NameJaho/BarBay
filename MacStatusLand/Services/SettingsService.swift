// MacStatusLand/MacStatusLand/Services/SettingsService.swift

import Foundation
import SwiftUI

/// 设置服务
class SettingsService: ObservableObject {
    static let shared = SettingsService()

    private let persistence = PersistenceService.shared

    /// 当前设置
    @Published private var settings: AppSettings

    private init() {
        self.settings = persistence.loadSettings()
    }

    // MARK: - 便捷访问器

    var launchAtLogin: Bool {
        get { settings.launchAtLogin }
        set {
            settings.launchAtLogin = newValue
            save()
        }
    }

    var appLanguage: String {
        get { settings.appLanguage }
        set {
            settings.appLanguage = newValue
            save()
        }
    }

    var hiddenIcons: Set<String> {
        get { settings.hiddenIcons }
        set {
            settings.hiddenIcons = newValue
            save()
        }
    }

    var pinnedIcons: [String] {
        get { settings.pinnedIcons }
        set {
            settings.pinnedIcons = newValue
            save()
        }
    }

    var iconDisplayNames: [String: String] {
        get { settings.iconDisplayNames }
        set {
            settings.iconDisplayNames = newValue
            save()
        }
    }

    /// 记录图标 ID 对应的可读名称，用于设置页中展示已隐藏/已置顶图标
    func recordIconDisplayName(_ name: String, for id: String) {
        guard !name.isEmpty, settings.iconDisplayNames[id] != name else { return }
        settings.iconDisplayNames[id] = name
        save()
    }

    /// 获取图标 ID 的可读名称（优先缓存名称，兜底解析 bundleID）
    func displayName(for id: String) -> String {
        if let cached = settings.iconDisplayNames[id], !cached.isEmpty {
            return cached
        }
        // id 格式通常为 "<bundleId>_<axIdentifier>"
        let bundlePart = id.components(separatedBy: "_").first ?? id
        if let lastSegment = bundlePart.components(separatedBy: ".").last, !lastSegment.isEmpty {
            return lastSegment
        }
        return id
    }

    func unhideIcon(_ id: String) {
        guard settings.hiddenIcons.contains(id) else { return }
        settings.hiddenIcons.remove(id)
        save()
    }

    func restoreAllHiddenIcons() {
        guard !settings.hiddenIcons.isEmpty else { return }
        settings.hiddenIcons.removeAll()
        save()
    }

    func unpinIcon(_ id: String) {
        guard settings.pinnedIcons.contains(id) else { return }
        settings.pinnedIcons.removeAll { $0 == id }
        save()
    }

    var autoCloseOnFocusLoss: Bool {
        get { settings.autoCloseOnFocusLoss }
        set {
            settings.autoCloseOnFocusLoss = newValue
            save()
        }
    }

    var hasCompletedFirstLaunch: Bool {
        get { settings.hasCompletedFirstLaunch }
        set {
            settings.hasCompletedFirstLaunch = newValue
            save()
        }
    }

    var autoHideLeftIcons: Bool {
        get { settings.autoHideLeftIcons }
        set {
            settings.autoHideLeftIcons = newValue
            save()
        }
    }

    var clickEmptyMenuBarToToggle: Bool {
        get { settings.clickEmptyMenuBarToToggle }
        set {
            settings.clickEmptyMenuBarToToggle = newValue
            save()
        }
    }

    var emptyMenuBarClickMode: String {
        get { settings.emptyMenuBarClickMode }
        set {
            settings.emptyMenuBarClickMode = newValue
            save()
        }
    }

    var popoverLayoutMode: String {
        get { settings.popoverLayoutMode }
        set {
            settings.popoverLayoutMode = newValue
            save()
        }
    }

    var hasSeenDividerHint: Bool {
        get { settings.hasSeenDividerHint }
        set {
            settings.hasSeenDividerHint = newValue
            save()
        }
    }

    // MARK: - 保存

    private func save() {
        persistence.saveSettings(settings)
    }

    // MARK: - 重置

    func resetToDefaults() {
        persistence.resetSettings()
        settings = persistence.loadSettings()
    }

    // MARK: - UI 辅助

    var languageOptions: [(value: String, label: String)] {
        return [("zh", "中文"), ("en", "English")]
    }

    var currentLanguageLabel: String {
        return appLanguage == "zh" ? "中文" : "English"
    }
}
