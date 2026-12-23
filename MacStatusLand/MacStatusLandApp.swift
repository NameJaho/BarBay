import SwiftUI

@available(macOS 14.0, *)
@main
struct MacStatusLandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}

@available(macOS 14.0, *)
class AppDelegate: NSObject, NSApplicationDelegate {
    private static let reopenNotificationName = Notification.Name("com.namejaho.BarBay.reopen")
    var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if runningApps.count > 1 {
            // 通知已在运行的 BarBay 实例弹出主面板，避免用户再次点击应用图标时毫无反馈
            DistributedNotificationCenter.default().postNotificationName(
                Self.reopenNotificationName,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            NSApp.terminate(nil)
            return
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalReopen),
            name: Self.reopenNotificationName,
            object: nil
        )

        statusBarController = StatusBarController()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusBarController?.revealAndShowPopover()
        return true
    }

    @objc private func handleExternalReopen() {
        DispatchQueue.main.async { [weak self] in
            self?.statusBarController?.revealAndShowPopover()
        }
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }
}
