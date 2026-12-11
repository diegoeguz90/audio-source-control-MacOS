import AppKit
import Combine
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
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let rootView = MenuBarView(
            audioMonitor: coordinator.audioMonitor,
            tapController: coordinator.tapController,
            volumeStore: coordinator.volumeStore
        )

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = [.preferredContentSize]

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hostingController

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        statusItem = item

        updateStatusItemIcon(hasActiveTaps: !coordinator.tapController.activeTappedPIDs.isEmpty)

        coordinator.tapController.$activeTappedPIDs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] pids in
                self?.updateStatusItemIcon(hasActiveTaps: !pids.isEmpty)
            }
            .store(in: &cancellables)
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }

        guard let button = statusItem?.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func updateStatusItemIcon(hasActiveTaps: Bool) {
        let symbolName = hasActiveTaps ? "slider.horizontal.3" : "speaker.wave.2.fill"
        let image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: "Audio Source Control"
        )
        image?.isTemplate = true
        statusItem?.button?.image = image
    }
}
