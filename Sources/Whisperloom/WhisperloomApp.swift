import AppKit
import Observation
import SwiftUI
import WhisperloomCore

@main
@MainActor
enum WhisperloomMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = WhisperloomAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@Observable
@MainActor
final class AppShellController {
    let coordinator: WhisperloomSessionCoordinator
    let hudController: HardwareHUDWindowController
    var selectedSection: WorkspaceSection = .home

    private var mainWindow: NSWindow?

    init() {
        let coordinator = WhisperloomSessionCoordinator()
        let hudController = HardwareHUDWindowController(coordinator: coordinator)
        coordinator.onHUDChange = { visible, context in
            hudController.updateVisibility(visible, context: context)
        }
        self.coordinator = coordinator
        self.hudController = hudController
    }

    var preferredScheme: ColorScheme? {
        switch coordinator.store.preferences.appearanceTheme {
        case .system: nil
        case .dark: .dark
        case .archivalPaper: .light
        }
    }

    func showMainWindow(section: WorkspaceSection? = nil) {
        if let section {
            selectedSection = section
        }

        let window: NSWindow
        if let existing = mainWindow {
            window = existing
        } else {
            let rootView = WorkspaceWindowRootView(shell: self)
            let hosting = NSHostingController(rootView: rootView)
            let created = NSWindow(contentViewController: hosting)
            created.title = "Whisperloom"
            created.titleVisibility = .hidden
            created.titlebarAppearsTransparent = true
            created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            created.toolbarStyle = .unified
            created.setContentSize(NSSize(width: 1040, height: 700))
            created.minSize = NSSize(width: 840, height: 560)
            created.isReleasedWhenClosed = false
            created.center()
            created.setFrameAutosaveName("WhisperloomMainWindow")
            self.mainWindow = created
            window = created
        }

        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}

private struct WorkspaceWindowRootView: View {
    @Bindable var shell: AppShellController

    var body: some View {
        WorkspaceRootView(
            coordinator: shell.coordinator,
            selectedSection: $shell.selectedSection
        )
        .preferredColorScheme(shell.preferredScheme)
    }
}

private struct MenuBarPopoverRootView: View {
    @Bindable var shell: AppShellController
    let onOpenWorkspace: (WorkspaceSection) -> Void

    var body: some View {
        MenuBarPopoverView(
            coordinator: shell.coordinator,
            onOpenWorkspace: onOpenWorkspace
        )
        .preferredColorScheme(shell.preferredScheme)
    }
}

@MainActor
final class WhisperloomAppDelegate: NSObject, NSApplicationDelegate {
    private var shell: AppShellController?
    private var statusItem: NSStatusItem?
    private var statusPopover: NSPopover?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shell = AppShellController()
        self.shell = shell

        installMainMenu()
        installStatusItem(shell: shell)
        observeStatusIcon(shell: shell)

        shell.coordinator.syncShortcutAndPermissions()
        shell.showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        shell?.showMainWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let coordinator = shell?.coordinator else { return }
        coordinator.permissions.refresh()
        if !coordinator.shortcutTapRunning {
            coordinator.syncShortcutAndPermissions()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Menu Bar Status Item (AppKit NSStatusItem + NSPopover)

    private func installStatusItem(shell: AppShellController) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = statusIconImage(recording: false)
            button.action = #selector(toggleStatusPopover(_:))
            button.target = self
            button.toolTip = "Whisperloom"
        }

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 296, height: 240)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverRootView(
                shell: shell,
                onOpenWorkspace: { [weak self] section in
                    self?.statusPopover?.performClose(nil)
                    self?.shell?.showMainWindow(section: section)
                }
            )
        )

        self.statusItem = item
        self.statusPopover = popover
    }

    private func observeStatusIcon(shell: AppShellController) {
        withObservationTracking {
            let busy = shell.coordinator.phase.isRecordingOrBusy
            statusItem?.button?.image = statusIconImage(recording: busy)
        } onChange: { [weak self, weak shell] in
            Task { @MainActor [weak self, weak shell] in
                guard let self, let shell else { return }
                self.observeStatusIcon(shell: shell)
            }
        }
    }

    private func statusIconImage(recording: Bool) -> NSImage? {
        let symbolName = recording ? "waveform.circle.fill" : "waveform"
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Whisperloom")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    @objc private func toggleStatusPopover(_ sender: Any?) {
        guard let popover = statusPopover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: - Standard macOS Main Menu

    private func installMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "Whisperloom")
        appMenu.addItem(withTitle: "About Whisperloom", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Whisperloom", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Whisperloom", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Edit menu (required for Cmd+C/V/X/A/Z in TextFields and TextEditors)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // Window menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        let showItem = NSMenuItem(title: "Show Whisperloom", action: #selector(openHomeFromMenu), keyEquivalent: "0")
        showItem.target = self
        windowMenu.addItem(showItem)
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    @objc private func openSettingsFromMenu() {
        shell?.showMainWindow(section: .settings)
    }

    @objc private func openHomeFromMenu() {
        shell?.showMainWindow(section: .home)
    }
}
