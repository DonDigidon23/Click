import SwiftUI
import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var studio: Studio?
    private var terminating = false

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let state = Studio()
        studio = state
        installMenu()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 590),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Click"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WorkspaceView(studio: state).ignoresSafeArea())
        window.contentMinSize = NSSize(width: 800, height: 560)
        window.center()
        window.setFrameAutosaveName("ClickWorkspace")
        self.window = window
        showWorkspace()
        state.installHotKeys()
        state.showInitialOnboarding()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWorkspace()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let studio, studio.busy else { return .terminateNow }
        guard !terminating else { return .terminateLater }
        terminating = true
        Task {
            await studio.stopAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func showSettings() { studio?.presentation = .settings }
    @objc private func showAbout() { studio?.presentation = .about }
    @objc private func showOnboarding() { studio?.showOnboarding() }

    @objc private func showWorkspace() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func installMenu() {
        let bar = NSMenu()
        let appMenu = NSMenu()
        let appItem = NSMenuItem()
        bar.addItem(appItem)
        appItem.submenu = appMenu
        let about = appMenu.addItem(withTitle: "О Click", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        let settings = appMenu.addItem(withTitle: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Скрыть Click", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Завершить Click", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Правка")
        let editItem = NSMenuItem(title: "Правка", action: nil, keyEquivalent: "")
        bar.addItem(editItem)
        editItem.submenu = edit
        for (title, sel, key) in [("Отменить", "undo:", "z"), ("Вырезать", "cut:", "x"), ("Скопировать", "copy:", "c"), ("Вставить", "paste:", "v"), ("Выделить всё", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(sel), keyEquivalent: key)
        }
        let windows = NSMenu(title: "Окно")
        let windowItem = NSMenuItem(title: "Окно", action: nil, keyEquivalent: "")
        bar.addItem(windowItem)
        windowItem.submenu = windows
        let show = windows.addItem(withTitle: "Открыть Click", action: #selector(showWorkspace), keyEquivalent: "0")
        show.target = self
        windows.addItem(withTitle: "Закрыть окно", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let help = NSMenu(title: "Справка")
        let helpItem = NSMenuItem(title: "Справка", action: nil, keyEquivalent: "")
        helpItem.submenu = help
        bar.addItem(helpItem)
        let onboarding = help.addItem(withTitle: "Начальная настройка Click…", action: #selector(showOnboarding), keyEquivalent: "")
        onboarding.target = self
        NSApp.helpMenu = help
        NSApp.mainMenu = bar
        NSApp.windowsMenu = windows
    }
}
