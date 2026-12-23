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
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let coordinator = AppCoordinator()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var outsideClickMonitor: Any?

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
        popover.delegate = self
        popover.contentViewController = hostingController

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        statusItem = item

        setStatusItemIcon()
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeOutsideClickMonitor()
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
        installOutsideClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.popover.isShown else { return }
                self.popover.performClose(nil)
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func setStatusItemIcon() {
        let image = NSImage(
            systemSymbolName: "speaker.wave.2.fill",
            accessibilityDescription: "Audio Source Control"
        )
        image?.isTemplate = true
        statusItem?.button?.image = image
    }
}
