import AppKit
import SwiftUI
import Combine

@available(macOS 14.0, *)
class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var settingsWindow: NSWindow?
    private var lastPopoverOpenDate: Date = .distantPast
    private var cancellables = Set<AnyCancellable>()

    override init() {
        super.init()
        setupStatusItem()
        setupPopover()
        observeSettings()

        // 首次启动时自动展开一次 popover，便于新用户快速发现入口
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self,
                  let button = self.statusItem?.button else { return }
            if !SettingsService.shared.hasCompletedFirstLaunch {
                self.showPopover(button: button)
                SettingsService.shared.hasCompletedFirstLaunch = true
            }
        }
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        cancellables.removeAll()
    }

    private func observeSettings() {
        SettingsService.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.statusItem?.button?.toolTip = "main_icon_tooltip".localized()
                    self?.settingsWindow?.title = "settings_window_title".localized()
                }
            }
            .store(in: &cancellables)
    }

    static let mainIconAutosaveName = "BarBay.MainIcon"

    private func setupStatusItem() {
        // 清理早期无 autosaveName 时遗留的异常 Item-0 位置缓存，避免主图标被推到分界左侧
        let legacyPosKey = "NSStatusItem Preferred Position Item-0"
        if UserDefaults.standard.object(forKey: legacyPosKey) != nil {
            UserDefaults.standard.removeObject(forKey: legacyPosKey)
        }

        // 首次启动时把主图标预设在较靠右的位置（数值越小越靠右），确保分界图标在其左侧
        let mainPosKey = "NSStatusItem Preferred Position \(Self.mainIconAutosaveName)"
        if UserDefaults.standard.object(forKey: mainPosKey) == nil {
            UserDefaults.standard.set(160, forKey: mainPosKey)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.mainIconAutosaveName
        statusItem = item

        if let button = item.button {
            let icon = BarBayStatusIcon.makeMenuBarImage()
            icon.accessibilityDescription = "BarBay"
            button.image = icon
            button.toolTip = "main_icon_tooltip".localized()
            button.action = #selector(togglePopover)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            // 启动 divider 服务（参考 Ice，通过 length=10000 挤压左侧图标，兼容刘海屏）
            PlaceholderService.shared.startObserving(mainButton: button)
        }
    }

    private func setupPopover() {
        let popover = NSPopover()
        popover.contentSize = NSSize(width: 372, height: 488)
        popover.behavior = .transient
        popover.animates = true

        let hostingController = NSHostingController(rootView: MenuBarPopoverView())
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        popover.contentViewController = hostingController

        self.popover = popover

        // 监听应用失焦
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appDidDeactivate(_:)),
            name: NSWorkspace.didDeactivateApplicationNotification,
            object: nil
        )

        // 监听 popover 内部"打开设置"请求（支持指定初始 Tab）
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOpenSettingsRequest(_:)),
            name: .menuBarDidRequestSettings,
            object: nil
        )
    }

    @objc func togglePopover() {
        guard let button = statusItem?.button else { return }

        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }

        showPopover(button: button)
    }

    /// 供重复打开应用时唤起主面板：确保主图标可见并展开 Popover
    func revealAndShowPopover() {
        PlaceholderService.shared.ensureMainIconVisible()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self = self, let button = self.statusItem?.button else { return }
            if self.popover?.isShown != true {
                self.showPopover(button: button)
            } else {
                self.popover?.contentViewController?.view.window?.makeKey()
            }
        }
    }

    private func showPopover(button: NSStatusBarButton) {
        if popover?.isShown == true {
            popover?.performClose(nil)
        } else {
            lastPopoverOpenDate = Date()
            popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // 激活 popover 窗口，确保搜索框与快捷键响应顺畅
            popover?.contentViewController?.view.window?.makeKey()
            NotificationCenter.default.post(name: .popoverDidOpen, object: nil)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let hideTitle = SettingsService.shared.autoHideLeftIcons
            ? "toggle_show_left".localized()
            : "toggle_hide_left".localized()
        let hideItem = NSMenuItem(title: hideTitle, action: #selector(toggleHideLeftIcons), keyEquivalent: "")
        hideItem.target = self
        menu.addItem(hideItem)

        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(title: "settings_menu".localized(), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "quit_menu".localized(), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func toggleHideLeftIcons() {
        SettingsService.shared.autoHideLeftIcons.toggle()
    }

    @objc private func handleOpenSettingsRequest(_ note: Notification) {
        let requestedTab = note.userInfo?["tab"] as? SettingsTab ?? .general
        openSettingsWindow(initialTab: requestedTab)
    }

    @objc func openSettings() {
        openSettingsWindow(initialTab: .general)
    }

    private func openSettingsWindow(initialTab: SettingsTab) {
        // 先收起 popover，避免弹窗和设置窗重叠
        if popover?.isShown == true {
            popover?.performClose(nil)
        }

        if let existing = settingsWindow {
            NotificationCenter.default.post(
                name: .settingsDidSelectTab,
                object: nil,
                userInfo: ["tab": initialTab]
            )
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        NSApp.setActivationPolicy(.regular)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "settings_window_title".localized()
        window.titlebarAppearsTransparent = false
        window.isMovableByWindowBackground = true
        window.contentViewController = NSHostingController(
            rootView: SettingsView(initialTab: initialTab)
        )
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.isReleasedWhenClosed = false

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsWindowWillClose),
            name: NSWindow.willCloseNotification,
            object: window
        )

        settingsWindow = window
    }

    @objc private func settingsWindowWillClose() {
        NotificationCenter.default.removeObserver(
            self,
            name: NSWindow.willCloseNotification,
            object: settingsWindow
        )
        settingsWindow = nil
        NSApp.setActivationPolicy(.accessory)
    }

    @objc private func appDidDeactivate(_ notification: Notification) {
        guard SettingsService.shared.autoCloseOnFocusLoss else { return }
        // 避免刚打开 popover 触发窗口焦点切换时误关闭自身
        guard Date().timeIntervalSince(lastPopoverOpenDate) > 0.35 else { return }
        if popover?.isShown == true {
            popover?.performClose(nil)
        }
    }

    @objc func quitApp() {
        NSApp.terminate(nil)
    }
}

extension Notification.Name {
    static let popoverDidOpen = Notification.Name("popoverDidOpen")
    static let menuBarDidRequestSettings = Notification.Name("menuBarDidRequestSettings")
    static let settingsDidSelectTab = Notification.Name("settingsDidSelectTab")
}
