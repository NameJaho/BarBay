// MacStatusLand/MacStatusLand/Models/AppSettings.swift

import Foundation

/// 应用设置
struct AppSettings: Codable {
    /// 启动时登录
    var launchAtLogin: Bool = false

    /// 应用语言
    var appLanguage: String = "zh"

    /// 已隐藏的图标 (icon id 集合)
    var hiddenIcons: Set<String> = []

    /// 已置顶的图标 (有序列表)
    var pinnedIcons: [String] = []

    /// 图标 ID 到可读应用名的缓存映射（用于设置页展示已隐藏/已置顶的图标名称）
    var iconDisplayNames: [String: String] = [:]

    /// 失焦自动关闭
    var autoCloseOnFocusLoss: Bool = true

    /// Whether user has completed first launch (seen popover)
    var hasCompletedFirstLaunch: Bool = false

    /// 自动隐藏 MacStatusLand 图标左侧所有图标
    var autoHideLeftIcons: Bool = false

    /// 点击菜单栏空白处切换显示/隐藏左侧图标
    var clickEmptyMenuBarToToggle: Bool = true

    /// 菜单栏空白处触发方式 ("single" = 单击, "double" = 双击)
    var emptyMenuBarClickMode: String = "single"

    /// Popover 图标布局模式 ("grid" 或 "list")
    var popoverLayoutMode: String = "grid"

    /// 是否已看过 divider 图标的首次使用引导
    var hasSeenDividerHint: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        appLanguage = try container.decodeIfPresent(String.self, forKey: .appLanguage) ?? "zh"
        hiddenIcons = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenIcons) ?? []
        pinnedIcons = try container.decodeIfPresent([String].self, forKey: .pinnedIcons) ?? []
        iconDisplayNames = try container.decodeIfPresent([String: String].self, forKey: .iconDisplayNames) ?? [:]
        autoCloseOnFocusLoss = try container.decodeIfPresent(Bool.self, forKey: .autoCloseOnFocusLoss) ?? true
        hasCompletedFirstLaunch = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedFirstLaunch) ?? false
        autoHideLeftIcons = try container.decodeIfPresent(Bool.self, forKey: .autoHideLeftIcons) ?? false
        clickEmptyMenuBarToToggle = try container.decodeIfPresent(Bool.self, forKey: .clickEmptyMenuBarToToggle) ?? true
        emptyMenuBarClickMode = try container.decodeIfPresent(String.self, forKey: .emptyMenuBarClickMode) ?? "single"
        popoverLayoutMode = try container.decodeIfPresent(String.self, forKey: .popoverLayoutMode) ?? "grid"
        hasSeenDividerHint = try container.decodeIfPresent(Bool.self, forKey: .hasSeenDividerHint) ?? false
    }
}
