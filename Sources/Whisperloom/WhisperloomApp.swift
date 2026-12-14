import AppKit
import SwiftUI
import WhisperloomCore

@main
struct WhisperloomApp: App {
    @NSApplicationDelegateAdaptor(WhisperloomAppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(
                coordinator: appDelegate.coordinator,
                selectedSection: Binding(
                    get: { appDelegate.selectedSection },
                    set: { appDelegate.selectedSection = $0 }
                ),
                onOpenWorkspace: { section in
                    appDelegate.showWorkspaceWindow(section: section)
                }
            )
            .preferredColorScheme(appDelegate.preferredColorScheme)
        } label: {
            Image(systemName: appDelegate.coordinator.phase.isRecordingOrBusy ? "waveform.circle.fill" : "waveform")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Deterministic AppKit window lifecycle for Whisperloom.
/// Guarantees the main workspace window ALWAYS opens and focuses when launched or reopened,
/// even with `LSUIElement = true` in `Info.plist`, and returns cleanly to menu-bar-only when closed.
@MainActor
@Observable
final class WhisperloomAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let coordinator: WhisperloomSessionCoordinator
    private let hudController: HardwareHUDWindowController
    var selectedSection: WorkspaceSection = .home

    private var workspaceWindow: NSWindow?

    override init() {
        let coordinator = WhisperloomSessionCoordinator()
        let hudController = HardwareHUDWindowController(coordinator: coordinator)
        coordinator.onHUDChange = { visible, context in
            hudController.updateVisibility(visible, context: context)
        }
        self.coordinator = coordinator
        self.hudController = hudController
        super.init()
    }

    var preferredColorScheme: ColorScheme? {
        switch coordinator.store.preferences.appearanceTheme {
        case .system: nil
        case .dark: .dark
        case .archivalPaper: .light
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        showWorkspaceWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWorkspaceWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func showWorkspaceWindow(section: WorkspaceSection? = nil) {
        if let section {
            selectedSection = section
        }

        NSApp.setActivationPolicy(.regular)
        let window = ensureWorkspaceWindow()
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        // Return quietly to menu-bar-only (.accessory) when the user closes the workspace window
        DispatchQueue.main.async {
            if self.workspaceWindow?.isVisible != true {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private func ensureWorkspaceWindow() -> NSWindow {
        if let existing = workspaceWindow {
            return existing
        }

        let rootView = WorkspaceRootContainer(appDelegate: self)
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Whisperloom"
        window.contentViewController = hostingController
        window.setContentSize(NSSize(width: 960, height: 640))
        window.minSize = NSSize(width: 800, height: 540)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.toolbarStyle = .unified
        window.collectionBehavior = [.moveToActiveSpace]
        window.center()

        self.workspaceWindow = window
        return window
    }
}

private struct WorkspaceRootContainer: View {
    let appDelegate: WhisperloomAppDelegate

    var body: some View {
        @Bindable var delegate = appDelegate
        WorkspaceRootView(
            coordinator: appDelegate.coordinator,
            selectedSection: $delegate.selectedSection
        )
        .preferredColorScheme(appDelegate.preferredColorScheme)
    }
}
