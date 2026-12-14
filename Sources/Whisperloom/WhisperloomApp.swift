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
        }
        .defaultSize(width: 960, height: 640)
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
            .preferredColorScheme(preferredScheme)
        } label: {
            Image(systemName: coordinator.phase.isRecordingOrBusy ? "waveform.circle.fill" : "waveform")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}
