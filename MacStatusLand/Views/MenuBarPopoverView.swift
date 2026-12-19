import SwiftUI
import AppKit

/// Popover 分类筛选器
private enum DeckFilter: Hashable {
    case all
    case pinned
    case category(IconCategory)
}

@available(macOS 14.0, *)
struct MenuBarPopoverView: View {
    @State private var viewModel: MenuBarViewModel
    private let skipInitialLoad: Bool
    @ObservedObject private var settings = SettingsService.shared
    @FocusState private var isSearchFocused: Bool
    @State private var selectedFilter: DeckFilter = .all
    @State private var selectedIconId: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(viewModel: MenuBarViewModel = MenuBarViewModel(), skipInitialLoad: Bool = false) {
        _viewModel = State(initialValue: viewModel)
        self.skipInitialLoad = skipInitialLoad
    }

    private var isGridMode: Bool {
        settings.popoverLayoutMode != "list"
    }

    var body: some View {
        VStack(spacing: 0) {
            brandHeaderSection

            controlDeckStrip
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            searchAndFilterSection

            hairlineDivider

            contentSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            hairlineDivider

            footerSection
        }
        .frame(width: 372, height: 488)
        .task {
            if !skipInitialLoad {
                await viewModel.discoverIcons()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .popoverDidOpen)) { _ in
            Task { await viewModel.refresh() }
        }
        .onChange(of: settings.hiddenIcons) { _, _ in
            viewModel.syncStateWithSettings()
        }
        .onChange(of: settings.pinnedIcons) { _, _ in
            viewModel.syncStateWithSettings()
        }
        .onChange(of: viewModel.searchText) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            selectedIconId = trimmed.isEmpty ? nil : displayedIcons.first?.id
        }
        .onKeyPress(.downArrow) {
            moveSelection(delta: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.return) {
            triggerSelectedIcon() ? .handled : .ignored
        }
        .onExitCommand {
            if viewModel.confirmingQuitAll {
                viewModel.cancelQuitAllConfirm()
            } else if !viewModel.searchText.isEmpty {
                viewModel.searchText = ""
            } else if selectedFilter != .all {
                selectedFilter = .all
            } else if selectedIconId != nil {
                selectedIconId = nil
            }
        }
    }

    // MARK: - 筛选后的数据集合

    private var displayedIcons: [IconItem] {
        switch selectedFilter {
        case .all:
            return viewModel.pinnedIcons + viewModel.unpinnedIcons
        case .pinned:
            return viewModel.pinnedIcons
        case .category(let category):
            return viewModel.filteredIcons.filter { $0.category == category }
        }
    }

    private var availableFilterCategories: [IconCategory] {
        let base = viewModel.filteredIcons
        return IconCategory.allCases.filter { cat in
            base.contains(where: { $0.category == cat })
        }
    }

    private func moveSelection(delta: Int) {
        let items = displayedIcons
        guard !items.isEmpty else {
            selectedIconId = nil
            return
        }
        guard let currentId = selectedIconId,
              let currentIdx = items.firstIndex(where: { $0.id == currentId }) else {
            selectedIconId = delta >= 0 ? items.first?.id : items.last?.id
            return
        }
        let nextIdx = (currentIdx + delta + items.count) % items.count
        selectedIconId = items[nextIdx].id
    }

    @discardableResult
    private func triggerSelectedIcon() -> Bool {
        let items = displayedIcons
        let target: IconItem?
        if let selectedIconId {
            target = items.first(where: { $0.id == selectedIconId })
        } else if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target = items.first
        } else {
            target = nil
        }
        guard let icon = target else { return false }
        viewModel.clickIcon(icon) { _ in }
        return true
    }

    // MARK: - Hairline Divider

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.5)
    }

    // MARK: - 1. 顶部品牌与视图切换栏

    private var brandHeaderSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if let appIcon = AppAssetLoader.appIconImage() {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 28, height: 28)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("BarBay")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)

                    Text(
                        viewModel.isLoading
                            ? "deck_subtitle_scanning".localized()
                            : "deck_subtitle_active".localizedFormat(nil, viewModel.visibleIcons.count)
                    )
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }

            Spacer(minLength: 6)

            // 布局模式胶囊切换器（网格卡片 ↔ 紧凑列表）
            HStack(spacing: 2) {
                LayoutModeButton(
                    systemName: "square.grid.2x2",
                    helpText: "deck_view_grid".localized(),
                    isSelected: isGridMode
                ) {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85)) {
                        settings.popoverLayoutMode = "grid"
                    }
                }

                LayoutModeButton(
                    systemName: "list.bullet",
                    helpText: "deck_view_list".localized(),
                    isSelected: !isGridMode
                ) {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85)) {
                        settings.popoverLayoutMode = "list"
                    }
                }
            }
            .padding(2.5)
            .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // 刷新
            ToolbarIconButton(
                systemName: "arrow.clockwise",
                helpText: "refresh".localized(),
                isDisabled: viewModel.isLoading,
                isSpinning: viewModel.isLoading && !reduceMotion
            ) {
                Task { await viewModel.refresh() }
            }
            .keyboardShortcut("r", modifiers: .command)

            // 偏好设置
            ToolbarIconButton(
                systemName: "gearshape",
                helpText: "settings_menu".localized()
            ) {
                NotificationCenter.default.post(
                    name: .menuBarDidRequestSettings,
                    object: nil,
                    userInfo: ["tab": SettingsTab.general]
                )
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    // MARK: - 2. 控制中心风格折叠控制条（含一键清理展开态）

    @ViewBuilder
    private var controlDeckStrip: some View {
        if viewModel.isQuittingAll {
            quittingProgressStrip
        } else if viewModel.confirmingQuitAll {
            quitAllConfirmStrip
        } else {
            HStack(spacing: 8) {
                // 左侧主折叠磁贴
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                        settings.autoHideLeftIcons.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(
                                    settings.autoHideLeftIcons
                                        ? AnyShapeStyle(
                                            LinearGradient(
                                                colors: [Color.accentColor, Color.indigo],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        : AnyShapeStyle(Color.primary.opacity(0.09))
                                )
                                .frame(width: 28, height: 28)

                            Image(systemName: settings.autoHideLeftIcons ? "sidebar.left" : "sidebar.leading")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(settings.autoHideLeftIcons ? .white : .secondary)
                        }

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(
                                (settings.autoHideLeftIcons
                                    ? "deck_collapse_title_hidden"
                                    : "deck_collapse_title_visible").localized()
                            )
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                            Text(
                                (settings.autoHideLeftIcons
                                    ? "deck_collapse_subtitle_hidden"
                                    : "deck_collapse_subtitle_visible").localized()
                            )
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Capsule()
                            .fill(settings.autoHideLeftIcons ? Color.accentColor : Color.primary.opacity(0.16))
                            .frame(width: 28, height: 16)
                            .overlay(alignment: settings.autoHideLeftIcons ? .trailing : .leading) {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 12, height: 12)
                                    .padding(2)
                                    .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
                            }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                settings.autoHideLeftIcons
                                    ? Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.11)
                                    : Color.primary.opacity(0.05)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(
                                settings.autoHideLeftIcons
                                    ? Color.accentColor.opacity(0.32)
                                    : Color.primary.opacity(0.07),
                                lineWidth: 0.75
                            )
                    )
                }
                .buttonStyle(.plain)

                // 右侧独立批量清理按钮
                BatchQuitTriggerTile(isDisabled: viewModel.quitAllTargets.isEmpty) {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85)) {
                        viewModel.requestQuitAll()
                    }
                }
            }
        }
    }

    private var quitAllConfirmStrip: some View {
        let count = viewModel.quitAllTargets.count
        return HStack(spacing: 9) {
            ZStack {
                Circle()
                    .stroke(Color.red.opacity(0.22), lineWidth: 2.2)
                Circle()
                    .trim(from: 0, to: viewModel.quitConfirmFraction)
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: viewModel.quitConfirmFraction)
            }
            .frame(width: 18, height: 18)

            Text("quit_all_inline_prompt".localizedFormat(nil, count))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button("cancel".localized()) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    viewModel.cancelQuitAllConfirm()
                }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)

            Button(role: .destructive) {
                viewModel.confirmQuitAll()
            } label: {
                Text("quit_all_confirm_short".localized())
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(.red)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.red.opacity(0.28), lineWidth: 0.75)
        )
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private var quittingProgressStrip: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            VStack(alignment: .leading, spacing: 3) {
                Text("quitting_progress_help".localizedFormat(nil, viewModel.quitProgressDone, viewModel.quitProgressTotal))
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()

                ProgressView(value: viewModel.quitProgressFraction)
                    .progressViewStyle(.linear)
                    .tint(.red)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    // MARK: - 3. 搜索框 + 横向分类筛选胶囊

    private var searchAndFilterSection: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSearchFocused ? Color.accentColor : Color.secondary)

                TextField("search_placeholder".localized(), text: $viewModel.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($isSearchFocused)
                    .onSubmit {
                        _ = triggerSelectedIcon()
                    }

                if !viewModel.searchText.isEmpty {
                    Button {
                        viewModel.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help("clear_search".localized())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                Color.primary.opacity(isSearchFocused ? 0.08 : 0.05),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isSearchFocused ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.07),
                        lineWidth: isSearchFocused ? 1 : 0.5
                    )
            )
            .padding(.horizontal, 12)

            // 仅在有图标且获得权限时显示分类胶囊条
            if viewModel.hasPermission && !viewModel.filteredIcons.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        FilterChip(
                            title: "deck_filter_all".localized(),
                            count: viewModel.filteredIcons.count,
                            dotColor: nil,
                            isSelected: selectedFilter == .all
                        ) {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                                selectedFilter = .all
                            }
                        }

                        if !viewModel.pinnedIcons.isEmpty {
                            FilterChip(
                                title: "deck_filter_pinned".localized(),
                                count: viewModel.pinnedIcons.count,
                                dotColor: .orange,
                                isSelected: selectedFilter == .pinned
                            ) {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                                    selectedFilter = .pinned
                                }
                            }
                        }

                        ForEach(availableFilterCategories, id: \.self) { category in
                            let count = viewModel.filteredIcons.filter { $0.category == category }.count
                            FilterChip(
                                title: category.displayName,
                                count: count,
                                dotColor: category.tint,
                                isSelected: selectedFilter == .category(category)
                            ) {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                                    selectedFilter = .category(category)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .padding(.bottom, 9)
    }

    // MARK: - 4. 主内容区域

    @ViewBuilder
    private var contentSection: some View {
        if viewModel.isLoading && viewModel.icons.isEmpty {
            loadingSection
        } else if !viewModel.hasPermission {
            noPermissionSection
        } else if displayedIcons.isEmpty {
            if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedFilter != .all {
                searchEmptyStateSection
            } else {
                emptyStateSection
            }
        } else if isGridMode {
            bayGridSection
        } else {
            compactListSection
        }
    }

    // MARK: - 视图模式 A：BarBay 网格磁贴视图（3 列 Bento Bay）

    private var bayGridSection: some View {
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]

        let showQuickDock = selectedFilter == .all && !viewModel.pinnedIcons.isEmpty
        let mainGridItems = showQuickDock ? viewModel.unpinnedIcons : displayedIcons

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    // 快捷常驻泊位（Quick Dock Tray）
                    if showQuickDock {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.orange)
                                Text("pinned_section_title".localized())
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(viewModel.pinnedIcons.count)")
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.orange.opacity(0.85))
                            }
                            .padding(.horizontal, 4)

                            LazyVGrid(columns: columns, spacing: 7) {
                                ForEach(viewModel.pinnedIcons) { icon in
                                    IconGridTile(
                                        icon: icon,
                                        isKeyboardSelected: selectedIconId == icon.id,
                                        isInQuickDock: true,
                                        onTap: { completion in
                                            selectedIconId = icon.id
                                            viewModel.clickIcon(icon, completion: completion)
                                        },
                                        onTogglePin: { viewModel.togglePin(icon) },
                                        onHide: { viewModel.hideIcon(icon) },
                                        onQuit: { force in viewModel.quitApp(icon, force: force) }
                                    )
                                    .id(icon.id)
                                }
                            }
                        }
                        .padding(8)
                        .background(
                            Color.orange.opacity(colorScheme == .dark ? 0.08 : 0.06),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.orange.opacity(0.18), lineWidth: 0.75)
                        )
                    }

                    // 主网格区
                    if !mainGridItems.isEmpty {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(mainGridItems) { icon in
                                IconGridTile(
                                    icon: icon,
                                    isKeyboardSelected: selectedIconId == icon.id,
                                    isInQuickDock: false,
                                    onTap: { completion in
                                        selectedIconId = icon.id
                                        viewModel.clickIcon(icon, completion: completion)
                                    },
                                    onTogglePin: { viewModel.togglePin(icon) },
                                    onHide: { viewModel.hideIcon(icon) },
                                    onQuit: { force in viewModel.quitApp(icon, force: force) }
                                )
                                .id(icon.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.automatic)
            .onChange(of: selectedIconId) { _, newId in
                guard let newId else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    // MARK: - 视图模式 B：紧凑列表视图

    private var compactListSection: some View {
        let items = displayedIcons
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(items) { icon in
                        CompactIconRow(
                            icon: icon,
                            isKeyboardSelected: selectedIconId == icon.id,
                            onTap: { completion in
                                selectedIconId = icon.id
                                viewModel.clickIcon(icon, completion: completion)
                            },
                            onTogglePin: { viewModel.togglePin(icon) },
                            onHide: { viewModel.hideIcon(icon) },
                            onQuit: { force in viewModel.quitApp(icon, force: force) }
                        )
                        .id(icon.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.automatic)
            .onChange(of: selectedIconId) { _, newId in
                guard let newId else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    // MARK: - 空态 / 权限态 / 加载态

    private var loadingSection: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.regular)
            Text("discovering_icons".localized())
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noPermissionSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.14))
                    .frame(width: 50, height: 50)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
            }

            VStack(spacing: 5) {
                Text("no_permission".localized())
                    .font(.system(size: 14, weight: .semibold))
                Text("no_permission_hint".localized())
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button("open_settings".localized()) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("recheck_permission".localized()) {
                        Task { await viewModel.refresh() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                } label: {
                    Label("reveal_app_in_finder".localized(), systemImage: "folder")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStateSection: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: 46, height: 46)
                BarBayStatusGlyph(width: 22, height: 12.5)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                Text("no_icons_found".localized())
                    .font(.system(size: 13.5, weight: .semibold))
                Text("no_icons_found_hint".localized())
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button("refresh".localized()) {
                Task { await viewModel.refresh() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchEmptyStateSection: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: 44, height: 44)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                Text("search_empty_title".localized())
                    .font(.system(size: 13.5, weight: .semibold))
                Text("search_empty_hint".localized())
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button("clear_search".localized()) {
                viewModel.searchText = ""
                selectedFilter = .all
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 5. 底部栏

    private var footerSection: some View {
        HStack(spacing: 6) {
            if viewModel.hiddenCount > 0 {
                FooterLinkButton(
                    title: "footer_hidden_count".localizedFormat(nil, viewModel.hiddenCount),
                    leadingIcon: "eye.slash",
                    trailingIcon: nil
                ) {
                    NotificationCenter.default.post(
                        name: .menuBarDidRequestSettings,
                        object: nil,
                        userInfo: ["tab": SettingsTab.bay]
                    )
                }
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(settings.autoHideLeftIcons ? Color.accentColor : Color.secondary.opacity(0.4))
                        .frame(width: 5.5, height: 5.5)

                    Text(
                        settings.clickEmptyMenuBarToToggle
                            ? (settings.emptyMenuBarClickMode == "double"
                                ? "footer_tip_empty_double_click"
                                : "footer_tip_empty_click").localized()
                            : (settings.autoHideLeftIcons ? "footer_left_hidden" : "footer_left_visible").localized()
                    )
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            FooterLinkButton(
                title: "GitHub",
                leadingIcon: nil,
                trailingIcon: "arrow.up.right"
            ) {
                if let url = URL(string: "https://github.com/NameJaho/BarBay") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - 网格磁贴卡片组件

@available(macOS 14.0, *)
private struct IconGridTile: View {
    let icon: IconItem
    let isKeyboardSelected: Bool
    let isInQuickDock: Bool
    let onTap: (@escaping (Bool) -> Void) -> Void
    let onTogglePin: () -> Void
    let onHide: () -> Void
    let onQuit: (Bool) -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @State private var showSuccess = false
    @State private var shakeTrigger: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var tileFill: Color {
        if isKeyboardSelected {
            return Color.accentColor.opacity(0.16)
        }
        if isHovered {
            return Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.085)
        }
        if isInQuickDock {
            return Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.045)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.045 : 0.038)
    }

    private var tileStroke: Color {
        if isKeyboardSelected {
            return Color.accentColor.opacity(0.45)
        }
        if isHovered {
            return Color.primary.opacity(0.14)
        }
        return Color.primary.opacity(0.065)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // 主点击卡片
            VStack(spacing: 6) {
                tileIcon
                    .frame(width: 32, height: 32)

                Text(icon.appName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 7)
            .padding(.top, 11)
            .padding(.bottom, 9)
            .frame(maxWidth: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .onTapGesture {
                triggerClick()
            }

            // 右上角反馈或悬停快捷置顶按钮（独立于主点击手势）
            Group {
                if showSuccess {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.green)
                        .padding(5)
                        .transition(.scale.combined(with: .opacity))
                } else if isHovered {
                    RowPinButton(isPinned: icon.isPinned, action: onTogglePin)
                        .padding(3)
                        .transition(.opacity)
                } else if icon.isPinned && !isInQuickDock {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.orange.opacity(0.8))
                        .padding(6)
                }
            }
        }
        .background(tileFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(tileStroke, lineWidth: isKeyboardSelected ? 1 : 0.6)
        )
        .scaleEffect(isPressed ? 0.95 : 1.0)
        .modifier(ShakeEffect(shakes: shakeTrigger))
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.65), value: isPressed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        .onHover { isHovered = $0 }
        .help(icon.subtitle.map { "\(icon.appName) · \($0)" } ?? icon.appName)
        .contextMenu {
            iconContextMenu(icon: icon, onTogglePin: onTogglePin, onHide: onHide, onQuit: onQuit)
        }
    }

    @ViewBuilder
    private var tileIcon: some View {
        if let image = icon.iconImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .shadow(color: .black.opacity(0.16), radius: 2.5, y: 1)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(icon.category.tint.opacity(0.15))
                Image(systemName: "app.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(icon.category.tint)
            }
        }
    }

    private func triggerClick() {
        isPressed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
            isPressed = false
        }
        onTap { success in
            if success {
                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.7)) {
                    showSuccess = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        showSuccess = false
                    }
                }
            } else if !reduceMotion {
                withAnimation(.linear(duration: 0.32)) {
                    shakeTrigger += 1
                }
            }
        }
    }
}

// MARK: - 紧凑列表行组件

@available(macOS 14.0, *)
private struct CompactIconRow: View {
    let icon: IconItem
    let isKeyboardSelected: Bool
    let onTap: (@escaping (Bool) -> Void) -> Void
    let onTogglePin: () -> Void
    let onHide: () -> Void
    let onQuit: (Bool) -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @State private var showSuccess = false
    @State private var shakeTrigger: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 10) {
                Group {
                    if let image = icon.iconImage {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .shadow(color: .black.opacity(0.14), radius: 1.5, y: 0.5)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(icon.category.tint.opacity(0.15))
                            Image(systemName: "app.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(icon.category.tint)
                        }
                    }
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 1) {
                    Text(icon.appName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let subtitle = icon.subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                triggerClick()
            }

            if showSuccess {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
            } else if isHovered {
                HStack(spacing: 4) {
                    RowPinButton(isPinned: icon.isPinned, action: onTogglePin)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            } else {
                HStack(spacing: 5) {
                    if icon.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange.opacity(0.8))
                    }
                    Text(icon.category.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(icon.category.tint.opacity(0.85))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(icon.category.tint.opacity(0.1), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(
                    isKeyboardSelected
                        ? Color.accentColor.opacity(0.14)
                        : (isHovered ? Color.primary.opacity(0.075) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .stroke(
                    isKeyboardSelected
                        ? Color.accentColor.opacity(0.35)
                        : (isHovered ? Color.primary.opacity(0.07) : Color.clear),
                    lineWidth: isKeyboardSelected ? 0.75 : 0.5
                )
        )
        .scaleEffect(isPressed ? 0.98 : 1.0)
        .modifier(ShakeEffect(shakes: shakeTrigger))
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.65), value: isPressed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        .onHover { isHovered = $0 }
        .contextMenu {
            iconContextMenu(icon: icon, onTogglePin: onTogglePin, onHide: onHide, onQuit: onQuit)
        }
    }

    private func triggerClick() {
        isPressed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
            isPressed = false
        }
        onTap { success in
            if success {
                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.7)) {
                    showSuccess = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        showSuccess = false
                    }
                }
            } else if !reduceMotion {
                withAnimation(.linear(duration: 0.32)) {
                    shakeTrigger += 1
                }
            }
        }
    }
}

@ViewBuilder
private func iconContextMenu(
    icon: IconItem,
    onTogglePin: @escaping () -> Void,
    onHide: @escaping () -> Void,
    onQuit: @escaping (Bool) -> Void
) -> some View {
    Button(action: onTogglePin) {
        Label(
            (icon.isPinned ? "context_unpin" : "context_pin").localized(),
            systemImage: icon.isPinned ? "pin.slash" : "pin"
        )
    }

    Button(action: onHide) {
        Label("context_hide".localized(), systemImage: "eye.slash")
    }

    if !(icon.appBundleIdentifier ?? "").hasPrefix("com.apple.") {
        Divider()

        Button(action: { onQuit(false) }) {
            Label("context_quit_app".localized(), systemImage: "power")
        }

        Button(role: .destructive, action: { onQuit(true) }) {
            Label("context_force_quit_app".localized(), systemImage: "xmark.octagon")
        }
    }
}

// MARK: - 轻量交互控件

@available(macOS 14.0, *)
private struct LayoutModeButton: View {
    let systemName: String
    let helpText: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .frame(width: 24, height: 22)
                .background(
                    isSelected ? Color(nsColor: .controlBackgroundColor).opacity(0.9) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .shadow(color: isSelected ? .black.opacity(0.1) : .clear, radius: 1, y: 0.5)
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

@available(macOS 14.0, *)
private struct BatchQuitTriggerTile: View {
    let isDisabled: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(
                    isDisabled
                        ? Color.secondary.opacity(0.35)
                        : (isHovered ? Color.red : Color.secondary)
                )
                .frame(width: 38, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            isHovered && !isDisabled
                                ? Color.red.opacity(0.12)
                                : Color.primary.opacity(0.05)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(
                            isHovered && !isDisabled
                                ? Color.red.opacity(0.28)
                                : Color.primary.opacity(0.07),
                            lineWidth: 0.75
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help("quit_all_button".localized())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

@available(macOS 14.0, *)
private struct FilterChip: View {
    let title: String
    let count: Int
    let dotColor: Color?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                if let dotColor {
                    Circle()
                        .fill(isSelected ? .white : dotColor)
                        .frame(width: 5.5, height: 5.5)
                }

                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))

                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .opacity(isSelected ? 0.85 : 0.6)
            }
            .foregroundStyle(isSelected ? .white : (isHovered ? .primary : .secondary))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                isSelected
                    ? Color.accentColor
                    : Color.primary.opacity(isHovered ? 0.085 : 0.05),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

@available(macOS 14.0, *)
private struct RowPinButton: View {
    let isPinned: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isPinned ? .orange : (isHovered ? .primary : .secondary))
                .frame(width: 21, height: 21)
                .background(
                    isHovered ? Color.primary.opacity(0.12) : Color.primary.opacity(0.05),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .help((isPinned ? "context_unpin" : "context_pin").localized())
        .onHover { isHovered = $0 }
    }
}

@available(macOS 14.0, *)
private struct ToolbarIconButton: View {
    let systemName: String
    let helpText: String
    var isDisabled: Bool = false
    var isSpinning: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.4) : (isHovered ? Color.primary : Color.secondary))
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .animation(
                    isSpinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                    value: isSpinning
                )
                .frame(width: 26, height: 26)
                .background(
                    isHovered && !isDisabled ? Color.primary.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(helpText)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

@available(macOS 14.0, *)
private struct FooterLinkButton: View {
    let title: String
    let leadingIcon: String?
    let trailingIcon: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                if let leadingIcon {
                    Image(systemName: leadingIcon)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                if let trailingIcon {
                    Image(systemName: trailingIcon)
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .foregroundStyle(isHovered ? .primary : .secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                isHovered ? Color.primary.opacity(0.075) : Color.clear,
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

/// 弹性左右微震动动画
private struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat

    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = sin(shakes * .pi * 6) * 5 * (1 - abs(shakes.truncatingRemainder(dividingBy: 1) - 0.5) * 0.4)
        return ProjectionTransform(CGAffineTransform(translationX: shakes == 0 ? 0 : translation, y: 0))
    }
}

/// 统一应用资源加载器（兼容 .app 打包与 swift run 模式）
enum AppAssetLoader {
    static func appIconImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url), img.size.width > 0 {
            return img
        }
        if let url = Bundle.module.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url), img.size.width > 0 {
            return img
        }
        return NSApp.applicationIconImage
    }

    static var appVersionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version ?? "1.0.0"
    }
}
