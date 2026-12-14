import AppKit
import SwiftUI
import WhisperloomCore

@main
struct WhisperloomApp: App {
    @NSApplicationDelegateAdaptor(WhisperloomAppDelegate.self) private var appDelegate
    @State private var coordinator: WhisperloomSessionCoordinator
    @State private var hudController: HardwareHUDWindowController
    @State private var selectedSection: WorkspaceSection = .home

    init() {
        let coordinator = WhisperloomSessionCoordinator()
        let hudController = HardwareHUDWindowController(coordinator: coordinator)
        coordinator.onHUDChange = { visible, context in
            hudController.updateVisibility(visible, context: context)
        }
        _coordinator = State(initialValue: coordinator)
        _hudController = State(initialValue: hudController)
    }

    private var preferredScheme: ColorScheme? {
        switch coordinator.store.preferences.appearanceTheme {
        case .system: nil
        case .dark: .dark
        case .archivalPaper: .light
        }
    }

    var body: some Scene {
        Window("Whisperloom", id: "workspace") {
            WorkspaceRootView(
                coordinator: coordinator,
                selectedSection: $selectedSection
            )
            .preferredColorScheme(preferredScheme)
            .onAppear {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        .defaultSize(width: 960, height: 640)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    selectedSection = .settings
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        MenuBarExtra {
            MenuBarPopoverView(
                coordinator: coordinator,
                selectedSection: $selectedSection
            )
            .preferredColorScheme(preferredScheme)
        } label: {
            Image(systemName: coordinator.phase.isRecordingOrBusy ? "waveform.circle.fill" : "waveform")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class WhisperloomAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Bring the workspace window cleanly to the front when launched explicitly via Finder / Spotlight / open
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
