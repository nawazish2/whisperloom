import AppKit
import SwiftUI
import WhisperloomCore

@main
struct WhisperloomApp: App {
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

    var body: some Scene {
        Window("Whisperloom", id: "workspace") {
            WorkspaceRootView(
                coordinator: coordinator,
                selectedSection: $selectedSection
            )
            .tint(WhisperloomTheme.accent)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 660)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    selectedSection = .settings
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        MenuBarExtra {
            MenuBarPopoverView(
                coordinator: coordinator,
                selectedSection: $selectedSection
            )
            .tint(WhisperloomTheme.accent)
        } label: {
            Image(systemName: coordinator.phase.isRecordingOrBusy ? "waveform.circle.fill" : "waveform")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}
