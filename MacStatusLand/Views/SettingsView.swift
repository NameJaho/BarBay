// BarBay SettingsView — macOS Native Sidebar Split-View Architecture

import SwiftUI
import AppKit

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case divider
    case bay
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "settings_nav_general".localized()
        case .divider: return "settings_nav_divider".localized()
        case .bay: return "settings_nav_bay".localized()
        case .about: return "settings_nav_about".localized()
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .divider: return "sidebar.left"
        case .bay: return "square.grid.2x2"
        case .about: return "sparkles"
        }
    }

    var badgeColor: Color {
        switch self {
        case .general: return .blue
        case .divider: return .purple
        case .bay: return .orange
        case .about: return .indigo
        }
    }
}

@available(macOS 14.0, *)
struct SettingsView: View {
    @ObservedObject private var settings = SettingsService.shared
    @State private var selectedTab: SettingsTab
    @State private var isAccessibilityTrusted = AccessibilityService.shared.isAccessibilityTrusted
    @State private var previewCollapsed = false
    @State private var showResetConfirm = false
    @Environment(\.colorScheme) private var colorScheme

    private let loginItemService = LoginItemService.shared

    init(initialTab: SettingsTab = .general) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebarColumn

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 0.75)

            detailColumn
        }
        .frame(width: 640, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            refreshSystemStates()
            previewCollapsed = settings.autoHideLeftIcons
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSystemStates()
        }
        .onReceive(NotificationCenter.default.publisher(for: .settingsDidSelectTab)) { note in
            if let tab = note.userInfo?["tab"] as? SettingsTab {
                withAnimation(.easeInOut(duration: 0.16)) {
                    selectedTab = tab
                }
            }
        }
    }

    private func refreshSystemStates() {
        isAccessibilityTrusted = AccessibilityService.shared.isAccessibilityTrusted
        let actualLoginState = loginItemService.isEnabled
        if settings.launchAtLogin != actualLoginState {
            settings.launchAtLogin = actualLoginState
        }
    }

    // MARK: - 左侧边栏（macOS 系统设置风格）

    private var sidebarColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部品牌身份卡
            HStack(spacing: 9) {
                if let appIcon = AppAssetLoader.appIconImage() {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 34, height: 34)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("BarBay")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.primary)
                    Text("v\(AppAssetLoader.appVersionString)")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 16)

            // 导航项列表
            VStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { tab in
                    SidebarNavItem(
                        tab: tab,
                        isSelected: selectedTab == tab,
                        badgeCount: tab == .bay ? settings.hiddenIcons.count : 0
                    ) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selectedTab = tab
                        }
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // 底部实时权限状态小指示条
            HStack(spacing: 6) {
                Circle()
                    .fill(isAccessibilityTrusted ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text((isAccessibilityTrusted ? "permission_granted_title" : "no_permission").localized())
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(width: 176)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.035 : 0.025))
    }

    // MARK: - 右侧内容详情画布

    private var detailColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch selectedTab {
                case .general:
                    generalPane
                case .divider:
                    dividerPane
                case .bay:
                    bayPane
                case .about:
                    aboutPane
                }
            }
            .padding(22)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func paneHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 2)
    }

    // MARK: - Pane 1: 通用与交互

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            paneHeader(
                title: "settings_general_header".localized(),
                subtitle: "settings_general_subheader".localized()
            )

            permissionBanner

            SettingsGroupCard(title: "general_section".localized()) {
                SettingsToggleRow(
                    icon: "power",
                    iconColor: .green,
                    title: "launch_at_login".localized(),
                    subtitle: "launch_at_login_desc".localized(),
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { newValue in
                            settings.launchAtLogin = newValue
                            do {
                                if newValue {
                                    try loginItemService.enable()
                                } else {
                                    try loginItemService.disable()
                                }
                            } catch {
                                settings.launchAtLogin = !newValue
                            }
                        }
                    )
                )

                cardDivider

                SettingsToggleRow(
                    icon: "rectangle.portrait.and.arrow.right",
                    iconColor: .blue,
                    title: "auto_close_focus_loss".localized(),
                    subtitle: "auto_close_focus_loss_desc".localized(),
                    isOn: $settings.autoCloseOnFocusLoss
                )
            }

            SettingsGroupCard(title: "appearance_section".localized()) {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemName: "square.grid.2x2", color: .teal)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("default_layout_mode".localized())
                            .font(.system(size: 13, weight: .medium))
                        Text("default_layout_mode_desc".localized())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Picker("", selection: $settings.popoverLayoutMode) {
                        Text("deck_view_grid".localized()).tag("grid")
                        Text("deck_view_list".localized()).tag("list")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 148)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                cardDivider

                HStack(spacing: 12) {
                    SettingsIconBadge(systemName: "globe", color: .cyan)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("app_language".localized())
                            .font(.system(size: 13, weight: .medium))
                        Text("app_language_desc".localized())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Picker("", selection: $settings.appLanguage) {
                        Text("简体中文").tag("zh")
                        Text("English").tag("en")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 148)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((isAccessibilityTrusted ? Color.green : Color.orange).opacity(0.15))
                    .frame(width: 34, height: 34)
                Image(systemName: isAccessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isAccessibilityTrusted ? .green : .orange)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text((isAccessibilityTrusted ? "permission_granted_title" : "no_permission").localized())
                    .font(.system(size: 12.5, weight: .semibold))
                Text((isAccessibilityTrusted ? "permission_granted_desc" : "no_permission_hint").localized())
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            if !isAccessibilityTrusted {
                HStack(spacing: 6) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("reveal_app_in_finder".localized())

                    Button("open_settings".localized()) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            } else {
                Button {
                    refreshSystemStates()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("recheck_permission".localized())
            }
        }
        .padding(12)
        .background(
            (isAccessibilityTrusted ? Color.green : Color.orange).opacity(0.065),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke((isAccessibilityTrusted ? Color.green : Color.orange).opacity(0.22), lineWidth: 0.75)
        )
    }

    // MARK: - Pane 2: 分界与折叠（含可交互预览条）

    private var dividerPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            paneHeader(
                title: "settings_divider_header".localized(),
                subtitle: "settings_divider_subheader".localized()
            )

            // 可交互菜单栏预览模拟器
            SettingsGroupCard(title: "settings_divider_preview".localized()) {
                VStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            previewCollapsed.toggle()
                        }
                    } label: {
                        HStack(spacing: 7) {
                            // 模拟左侧应用菜单
                            HStack(spacing: 6) {
                                Image(systemName: "apple.logo")
                                Text("Finder")
                                    .fontWeight(.semibold)
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)

                            Spacer(minLength: 6)

                            // 左侧可折叠图标（点击预览条空白处可动画折叠/展开！）
                            if !previewCollapsed {
                                HStack(spacing: 6) {
                                    Image(systemName: "cloud.fill")
                                    Image(systemName: "music.note")
                                    Image(systemName: "bolt.fill")
                                }
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary.opacity(0.75))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(style: StrokeStyle(lineWidth: 0.9, dash: [3, 2]))
                                        .foregroundStyle(.purple.opacity(0.45))
                                )
                                .transition(.opacity.combined(with: .move(edge: .trailing)))

                                // 分界图标
                                Image(systemName: "sidebar.left")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 3.5)
                                    .background(Color.purple.opacity(0.15), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .transition(.opacity)
                            } else {
                                Text("footer_left_hidden".localized())
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.purple.opacity(0.12), in: Capsule())
                                    .transition(.opacity)
                            }

                            // 主控图标（BarBay 胶囊）
                            BarBayStatusGlyph(width: 17, height: 9.5)
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 4.5)
                                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                            // 系统托盘
                            HStack(spacing: 6) {
                                Image(systemName: "wifi")
                                Image(systemName: "battery.100")
                                Text("9:41")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .monospacedDigit()
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.primary.opacity(0.09), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)

                    HStack {
                        Text("settings_divider_preview_hint".localized())
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("diagram_divider_left_of_main".localized())
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.purple)
                    }
                }
                .padding(13)
            }

            SettingsGroupCard(title: "settings_divider_controls".localized()) {
                SettingsToggleRow(
                    icon: "sidebar.left",
                    iconColor: .purple,
                    title: "settings.auto_hide_left_icons".localized(),
                    subtitle: "settings.auto_hide_left_icons.hint".localized(),
                    isOn: $settings.autoHideLeftIcons
                )
                .onChange(of: settings.autoHideLeftIcons) { _, newValue in
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        previewCollapsed = newValue
                    }
                }

                cardDivider

                SettingsToggleRow(
                    icon: "cursorarrow.click.2",
                    iconColor: .teal,
                    title: "settings.click_empty_menubar_toggle".localized(),
                    subtitle: "settings.click_empty_menubar_toggle.hint".localized(),
                    isOn: $settings.clickEmptyMenuBarToToggle
                )

                if settings.clickEmptyMenuBarToToggle {
                    cardDivider

                    HStack(spacing: 12) {
                        SettingsIconBadge(systemName: "hand.tap.fill", color: .blue)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("settings.empty_click_mode".localized())
                                .font(.system(size: 13, weight: .medium))
                            Text("settings.empty_click_mode.hint".localized())
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Picker("", selection: $settings.emptyMenuBarClickMode) {
                            Text("settings.empty_click_single".localized()).tag("single")
                            Text("settings.empty_click_double".localized()).tag("double")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 128)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .transition(.opacity)
                }
            }

            SettingsGroupCard(title: "about_icons_section".localized()) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .top, spacing: 11) {
                        SettingsIconBadge(systemName: "sidebar.left", color: .purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("about_divider_icon_title".localized())
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("about_divider_icon_desc".localized())
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    cardDivider

                    HStack(alignment: .top, spacing: 11) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                                .frame(width: 28, height: 28)
                            BarBayStatusGlyph(width: 17, height: 9.5)
                                .foregroundStyle(Color.accentColor)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("about_main_icon_title".localized())
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("about_main_icon_desc".localized())
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .padding(.top, 1.5)
                        Text("about_order_warning".localized())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(13)
            }
        }
    }

    // MARK: - Pane 3: 图标收纳（常驻 + 隐藏恢复）

    private var bayPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            paneHeader(
                title: "settings_bay_header".localized(),
                subtitle: "settings_bay_subheader".localized()
            )

            SettingsGroupCard(
                title: "pinned_manage_section".localized(),
                trailingText: settings.pinnedIcons.isEmpty ? nil : "\(settings.pinnedIcons.count)"
            ) {
                if settings.pinnedIcons.isEmpty {
                    emptyManageRow(icon: "pin", text: "pinned_manage_empty".localized())
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(settings.pinnedIcons.enumerated()), id: \.element) { idx, iconId in
                            if idx > 0 { cardDivider }
                            HStack(spacing: 10) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                    .frame(width: 20)
                                Text(settings.displayName(for: iconId))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Button("context_unpin".localized()) {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        settings.unpinIcon(iconId)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        }
                    }
                }
            }

            SettingsGroupCard(
                title: "hidden_manage_section".localized(),
                trailingActionTitle: settings.hiddenIcons.isEmpty ? nil : "restore_all_hidden".localized(),
                trailingAction: {
                    withAnimation(.easeOut(duration: 0.16)) {
                        settings.restoreAllHiddenIcons()
                    }
                }
            ) {
                let sortedHidden = settings.hiddenIcons.sorted {
                    settings.displayName(for: $0).localizedCompare(settings.displayName(for: $1)) == .orderedAscending
                }
                if sortedHidden.isEmpty {
                    emptyManageRow(icon: "eye.slash", text: "hidden_manage_empty".localized())
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sortedHidden.enumerated()), id: \.element) { idx, iconId in
                            if idx > 0 { cardDivider }
                            HStack(spacing: 10) {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20)
                                Text(settings.displayName(for: iconId))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Button("restore_icon".localized()) {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        settings.unhideIcon(iconId)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        }
                    }
                }
            }
        }
    }

    private func emptyManageRow(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Pane 4: 关于 BarBay

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                if let appIcon = AppAssetLoader.appIconImage() {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 68, height: 68)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("BarBay")
                            .font(.system(size: 20, weight: .bold))
                        Text("v\(AppAssetLoader.appVersionString)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }

                    Text("about_tagline".localized())
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 2)

            SettingsGroupCard(title: "about_links_section".localized()) {
                SettingsLinkRow(
                    icon: "chevron.left.forwardslash.chevron.right",
                    iconColor: .primary,
                    title: "GitHub",
                    subtitle: "about_repo_subtitle".localized(),
                    urlString: "https://github.com/NameJaho/BarBay"
                )

                cardDivider

                SettingsLinkRow(
                    icon: "bubble.left.and.exclamationmark.bubble.right.fill",
                    iconColor: .orange,
                    title: "about_feedback".localized(),
                    subtitle: "about_feedback_desc".localized(),
                    urlString: "https://github.com/NameJaho/BarBay/issues"
                )

                cardDivider

                HStack(alignment: .top, spacing: 12) {
                    SettingsIconBadge(systemName: "doc.text.fill", color: .indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("about_license_title".localized())
                            .font(.system(size: 13, weight: .medium))
                        Text("about_license_desc".localized())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            SettingsGroupCard(title: "about_maintenance_section".localized()) {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemName: "arrow.counterclockwise", color: .red)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("reset_settings_title".localized())
                            .font(.system(size: 13, weight: .medium))
                        Text("reset_settings_desc".localized())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if showResetConfirm {
                        HStack(spacing: 6) {
                            Button("cancel".localized()) {
                                withAnimation { showResetConfirm = false }
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.small)

                            Button(role: .destructive) {
                                settings.resetToDefaults()
                                withAnimation { showResetConfirm = false }
                            } label: {
                                Text("reset_settings_confirm".localized())
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .controlSize(.small)
                        }
                    } else {
                        Button("reset_settings_button".localized()) {
                            withAnimation { showResetConfirm = true }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 0.5)
            .padding(.leading, 54)
    }
}

// MARK: - 侧边栏与卡片组件

@available(macOS 14.0, *)
private struct SidebarNavItem: View {
    let tab: SettingsTab
    let isSelected: Bool
    let badgeCount: Int
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? tab.badgeColor : tab.badgeColor.opacity(0.15))
                        .frame(width: 24, height: 24)
                    Image(systemName: tab.systemImage)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : tab.badgeColor)
                }

                Text(tab.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)

                Spacer()

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.primary.opacity(0.09)
                            : (isHovered ? Color.primary.opacity(0.045) : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

@available(macOS 14.0, *)
private struct SettingsGroupCard<Content: View>: View {
    let title: String
    var trailingText: String? = nil
    var trailingActionTitle: String? = nil
    var trailingAction: (() -> Void)? = nil
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if let trailingText {
                    Text(trailingText)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }

                if let trailingActionTitle, let trailingAction {
                    Button(trailingActionTitle, action: trailingAction)
                        .buttonStyle(.borderless)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content
            }
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(colorScheme == .dark ? 0.62 : 0.96),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.1 : 0.08), lineWidth: 0.75)
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.14 : 0.035),
                radius: colorScheme == .dark ? 5 : 2.5,
                y: 1
            )
        }
    }
}

@available(macOS 14.0, *)
private struct SettingsIconBadge: View {
    let systemName: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color.opacity(0.14))
                .frame(width: 28, height: 28)
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
        }
    }
}

@available(macOS 14.0, *)
private struct SettingsToggleRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingsIconBadge(systemName: icon, color: iconColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

@available(macOS 14.0, *)
private struct SettingsLinkRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let urlString: String
    @State private var isHovered = false

    var body: some View {
        Button {
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: icon, color: iconColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHovered ? .primary : .tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isHovered ? Color.primary.opacity(0.04) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
