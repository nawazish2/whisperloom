import AppKit
import Observation
import SwiftUI
import WhisperloomCore

@main
struct WhisperloomApp: App {
    @NSApplicationDelegateAdaptor(WhisperloomAppDelegate.self) private var appDelegate
    @State private var shell: AppShellController

    init() {
        let shell = AppShellController()
        WhisperloomAppDelegate.sharedShell = shell
        _shell = State(initialValue: shell)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(
                coordinator: shell.coordinator,
                onOpenWorkspace: { section in
                    shell.showMainWindow(section: section)
                }
            )
            .preferredColorScheme(shell.preferredScheme)
        } label: {
            Image(systemName: shell.coordinator.phase.isRecordingOrBusy ? "waveform.circle.fill" : "waveform")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    shell.showMainWindow(section: .settings)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .windowArrangement) {
                Button("Show Whisperloom") {
                    shell.showMainWindow()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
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
            created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            created.toolbarStyle = .unified
            created.setContentSize(NSSize(width: 980, height: 660))
            created.minSize = NSSize(width: 800, height: 540)
            created.isReleasedWhenClosed = false
            created.center()
            created.setFrameAutosaveName("WhisperloomMainWindow")
            self.mainWindow = created
            window = created
        }

        NSApp.setActivationPolicy(.regular)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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

@MainActor
final class WhisperloomAppDelegate: NSObject, NSApplicationDelegate {
    static var sharedShell: AppShellController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let shell = Self.sharedShell else { return }
        shell.coordinator.syncShortcutAndPermissions()
        shell.showMainWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            shell.showMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.sharedShell?.showMainWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let coordinator = Self.sharedShell?.coordinator else { return }
        coordinator.permissions.refresh()
        if !coordinator.shortcutTapRunning {
            coordinator.syncShortcutAndPermissions()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
