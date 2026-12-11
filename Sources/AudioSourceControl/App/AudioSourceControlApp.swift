import AppKit
import SwiftUI

@MainActor
final class AppCoordinator: ObservableObject {
    let audioMonitor = AudioMonitor()
    let tapController = ProcessTapController()
    let volumeStore = VolumeStore()

    init() {
        audioMonitor.onDefaultOutputDeviceChanged = { [weak self] newDevice in
            guard let self else { return }
            self.tapController.handleDefaultOutputDeviceChanged(
                to: newDevice,
                processes: self.audioMonitor.apps
            )
        }

        audioMonitor.onOutputDevicesChanged = { [weak self] _ in
            guard let self else { return }
            self.tapController.handleOutputDevicesChanged(
                audioMonitor: self.audioMonitor,
                volumeStore: self.volumeStore
            )
        }

        audioMonitor.onProcessTerminated = { [weak self] pid in
            self?.tapController.removeTap(for: pid)
        }

        audioMonitor.onProcessesUpdated = { [weak self] processes in
            guard let self else { return }
            self.tapController.syncPersistedPreferences(
                for: processes,
                audioMonitor: self.audioMonitor,
                volumeStore: self.volumeStore
            )
        }

        // Initial sync for already-running apps that have saved preferences
        tapController.syncPersistedPreferences(
            for: audioMonitor.apps,
            audioMonitor: audioMonitor,
            volumeStore: volumeStore
        )
    }

    func shutdown() {
        tapController.teardownAll()
        audioMonitor.stopMonitoring()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    let coordinator = AppCoordinator()

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
    }
}

@main
struct AudioSourceControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(
                audioMonitor: appDelegate.coordinator.audioMonitor,
                tapController: appDelegate.coordinator.tapController,
                volumeStore: appDelegate.coordinator.volumeStore
            )
        } label: {
            MenuBarLabel(tapController: appDelegate.coordinator.tapController)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var tapController: ProcessTapController

    var body: some View {
        Image(systemName: tapController.activeTappedPIDs.isEmpty
              ? "speaker.wave.2.fill"
              : "slider.horizontal.3")
    }
}
