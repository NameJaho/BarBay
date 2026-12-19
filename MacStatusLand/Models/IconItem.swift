// MacStatusLand/MacStatusLand/Models/IconItem.swift

import Foundation
import AppKit
import SwiftUI

/// 图标数据模型
struct IconItem: Identifiable, Codable, Equatable {
    /// 唯一标识 (bundleIdentifier)
    let id: String
    
    /// 应用名称
    let appName: String

    /// Bundle Identifier / AXIdentifier 片段
    let bundleIdentifier: String

    /// 可选副标题（当同一应用存在多个状态栏图标时用于区分）
    var subtitle: String?

    /// 是否置顶
    var isPinned: Bool = false
    
    /// 是否隐藏
    var isHidden: Bool = false

    /// 最后使用时间
    var lastUsed: Date?

    /// 图标分类
    var category: IconCategory = .thirdParty

    // MARK: - 运行时属性（不序列化）

    /// 缓存的 AXUIElement 引用
    var axElement: AXUIElement?

    /// 缓存的图标图像
    var iconImage: NSImage?

    /// 拥有此图标的 app 的真实 bundle identifier（区别于 `bundleIdentifier` — 后者存的是 AXIdentifier 用作 UI key）
    var appBundleIdentifier: String?

    /// 拥有此图标的 app 的 PID（bundle ID 缺失时兜底）
    var appPID: pid_t?
    
    // MARK: - Codable
    
    enum CodingKeys: String, CodingKey {
        case id, appName, bundleIdentifier, subtitle, isPinned, isHidden, lastUsed, category
    }
    
    // MARK: - Equatable
    
    static func == (lhs: IconItem, rhs: IconItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.appName == rhs.appName &&
        lhs.bundleIdentifier == rhs.bundleIdentifier &&
        lhs.subtitle == rhs.subtitle &&
        lhs.isPinned == rhs.isPinned &&
        lhs.isHidden == rhs.isHidden
    }
}

/// 图标分类
enum IconCategory: String, Codable, CaseIterable {
    case network
    case utility
    case media
    case thirdParty
    case system

    var displayName: String {
        switch self {
        case .system: return "category_system".localized()
        case .network: return "category_network".localized()
        case .media: return "category_media".localized()
        case .utility: return "category_utility".localized()
        case .thirdParty: return "category_third_party".localized()
        }
    }

    /// 分组头左侧图标
    var sfSymbol: String {
        switch self {
        case .system: return "apple.logo"
        case .network: return "network"
        case .media: return "music.note"
        case .utility: return "wrench.and.screwdriver"
        case .thirdParty: return "square.grid.2x2"
        }
    }

    /// 分组头 tint
    var tint: Color {
        switch self {
        case .system: return .secondary
        case .network: return .blue
        case .media: return .pink
        case .utility: return .orange
        case .thirdParty: return .indigo
        }
    }

    /// 根据 bundleIdentifier 与 appName 自动分类
    static func classify(bundleIdentifier: String, appName: String = "") -> IconCategory {
        let id = bundleIdentifier.lowercased()
        let name = appName.lowercased()
        let combined = "\(id) \(name)"

        // 系统类优先：避免 com.apple.* 被关键词误归类
        if id.hasPrefix("com.apple.") {
            return .system
        }

        // 网络 / 代理 / VPN
        let networkKeywords = [
            "wifi", "bluetooth", "vpn", "proxy", "clash", "surge", "shadow",
            "v2ray", "tailscale", "wireguard", "warp", "sing-box", "singbox",
            "mihomo", "stash", "loon", "quantumult", "nekoray", "flclash",
            "cloudflare", "zerotier", "network", "charles", "proxyman"
        ]
        if networkKeywords.contains(where: { combined.contains($0) }) {
            return .network
        }

        // 媒体类
        let mediaKeywords = [
            "music", "spotify", "podcast", "video", "audio", "player", "radio",
            "netease", "qqmusic", "iina", "vlc", "sound", "volume", "eqmac",
            "boom", "airplay", "obs", "screenstudio"
        ]
        if mediaKeywords.contains(where: { combined.contains($0) }) {
            return .media
        }

        // 工具 / 效率 / 监控 / 开发类
        let utilityKeywords = [
            "calendar", "clock", "calculator", "notes", "reminder", "todo",
            "weather", "utils", "utility", "monitor", "stats", "istat",
            "battery", "cpu", "gpu", "memory", "lemon", "clean", "clip",
            "copy", "paste", "shot", "snip", "pixpin", "cleanshot", "raycast",
            "alfred", "docker", "orbstack", "bob", "easydict", "translate",
            "input", "rime", "sogou", "squirrel", "karabiner", "hammerspoon",
            "rectangle", "magnet", "betterdisplay", "aldente", "macs fan",
            "coconut", "bartender", "jordanbaird", "1password", "bitwarden",
            "keepass", "drive", "alidrive", "alicloud", "baidunetdisk", "dropbox",
            "onedrive", "syncthing", "wps", "office"
        ]
        if utilityKeywords.contains(where: { combined.contains($0) }) {
            return .utility
        }

        return .thirdParty
    }
}
