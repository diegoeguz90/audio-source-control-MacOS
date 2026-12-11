import AppKit
import CoreAudio
import Foundation

struct OutputDeviceInfo: Equatable, Identifiable, Hashable {
    let id: AudioObjectID
    let uid: String
    let name: String
}

struct AudioAppProcess: Identifiable, Equatable {
    let id: pid_t
    let processObjectID: AudioObjectID
    let pid: pid_t
    let bundleIdentifier: String?
    let name: String
    let icon: NSImage?
    let isRunningOutput: Bool

    static func == (lhs: AudioAppProcess, rhs: AudioAppProcess) -> Bool {
        lhs.id == rhs.id &&
        lhs.processObjectID == rhs.processObjectID &&
        lhs.bundleIdentifier == rhs.bundleIdentifier &&
        lhs.name == rhs.name &&
        lhs.isRunningOutput == rhs.isRunningOutput
    }
}

@MainActor
final class AudioMonitor: ObservableObject {
    @Published private(set) var apps: [AudioAppProcess] = []
    @Published private(set) var defaultOutputDevice: OutputDeviceInfo?
    @Published private(set) var outputDevices: [OutputDeviceInfo] = []

    var onDefaultOutputDeviceChanged: ((OutputDeviceInfo) -> Void)?
    var onOutputDevicesChanged: (([OutputDeviceInfo]) -> Void)?
    var onProcessTerminated: ((pid_t) -> Void)?
    var onProcessesUpdated: (([AudioAppProcess]) -> Void)?

    private var processListListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultOutputListenerBlock: AudioObjectPropertyListenerBlock?
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var processOutputListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var workspaceObserver: NSObjectProtocol?
    private let listenerQueue = DispatchQueue(label: "com.audiosourcecontrol.audiomonitor", qos: .userInitiated)

    init() {
        startMonitoring()
    }

    deinit {
        // Cleanup happens explicitly via stopMonitoring() in applicationWillTerminate;
        // deinit cannot call @MainActor-isolated methods directly in Swift 6.
    }

    func startMonitoring() {
        refreshOutputDevices()
        refreshDefaultOutputDevice()
        refreshProcessList()
        installSystemListeners()
        installWorkspaceObserver()
    }

    func stopMonitoring() {
        let systemObject = AudioObjectID(kAudioObjectSystemObject)

        if let block = processListListenerBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, listenerQueue, block)
            processListListenerBlock = nil
        }

        if let block = defaultOutputListenerBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, listenerQueue, block)
            defaultOutputListenerBlock = nil
        }

        if let block = devicesListenerBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, listenerQueue, block)
            devicesListenerBlock = nil
        }

        for (objectID, block) in processOutputListeners {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(objectID, &address, listenerQueue, block)
        }
        processOutputListeners.removeAll()

        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceObserver = nil
        }
    }

    func refreshAll() {
        refreshOutputDevices()
        refreshDefaultOutputDevice()
        refreshProcessList()
    }

    func resolveOutputDeviceUID(preferredUID: String?) -> String? {
        if let preferredUID, outputDevices.contains(where: { $0.uid == preferredUID }) {
            return preferredUID
        }
        return defaultOutputDevice?.uid
    }

    // MARK: - Core Audio Listeners

    private func installSystemListeners() {
        let systemObject = AudioObjectID(kAudioObjectSystemObject)

        var processListAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let processBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshProcessList()
            }
        }
        if AudioObjectAddPropertyListenerBlock(systemObject, &processListAddress, listenerQueue, processBlock) == noErr {
            processListListenerBlock = processBlock
        }

        var defaultOutputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let outputBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshDefaultOutputDevice()
            }
        }
        if AudioObjectAddPropertyListenerBlock(systemObject, &defaultOutputAddress, listenerQueue, outputBlock) == noErr {
            defaultOutputListenerBlock = outputBlock
        }

        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshOutputDevices()
                self?.refreshDefaultOutputDevice()
            }
        }
        if AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, listenerQueue, devicesBlock) == noErr {
            devicesListenerBlock = devicesBlock
        }
    }

    private func installWorkspaceObserver() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            let pid = app.processIdentifier
            Task { @MainActor [weak self] in
                self?.onProcessTerminated?(pid)
                self?.refreshProcessList()
            }
        }
    }

    // MARK: - Output Devices

    private func refreshOutputDevices() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr,
              size > 0 else {
            return
        }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var deviceIDs = [AudioObjectID](repeating: kAudioObjectUnknown, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &deviceIDs) == noErr else {
            return
        }

        var devices: [OutputDeviceInfo] = []
        for deviceID in deviceIDs where deviceID != kAudioObjectUnknown {
            guard hasOutputChannels(deviceID: deviceID),
                  let uid = getDeviceUID(deviceID: deviceID),
                  !uid.hasPrefix("com.audiosourcecontrol.agg."),
                  let name = getDeviceName(deviceID: deviceID) else {
                continue
            }
            devices.append(OutputDeviceInfo(id: deviceID, uid: uid, name: name))
        }

        devices.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if outputDevices != devices {
            outputDevices = devices
            onOutputDevicesChanged?(devices)
        }
    }

    private func hasOutputChannels(deviceID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioBufferList>.size else {
            return false
        }

        let bufferListPtr = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { bufferListPtr.deallocate() }

        let typedPtr = bufferListPtr.assumingMemoryBound(to: AudioBufferList.self)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, typedPtr) == noErr else {
            return false
        }

        let buffers = UnsafeMutableAudioBufferListPointer(typedPtr)
        return buffers.contains { $0.mNumberChannels > 0 }
    }

    // MARK: - Default Output Device

    private func refreshDefaultOutputDevice() {
        guard let deviceID = getDefaultOutputDeviceID(),
              let uid = getDeviceUID(deviceID: deviceID),
              let name = getDeviceName(deviceID: deviceID) else {
            return
        }

        let newInfo = OutputDeviceInfo(id: deviceID, uid: uid, name: name)
        if defaultOutputDevice != newInfo {
            let hadPrevious = defaultOutputDevice != nil
            defaultOutputDevice = newInfo
            if hadPrevious {
                onDefaultOutputDeviceChanged?(newInfo)
            }
        }
    }

    private func getDefaultOutputDeviceID() -> AudioObjectID? {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private func getDeviceUID(deviceID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &uid) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfUID = uid else { return nil }
        return cfUID as String
    }

    private func getDeviceName(deviceID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfName = name else { return nil }
        return cfName as String
    }

    // MARK: - Audio Process Discovery

    private func refreshProcessList() {
        let objectIDs = fetchProcessObjectList()
        let selfPID = ProcessInfo.processInfo.processIdentifier

        var discovered: [AudioAppProcess] = []
        var activePIDs = Set<pid_t>()
        var trackedObjectIDs = Set<AudioObjectID>()

        for objectID in objectIDs {
            guard let pid = getProcessPID(objectID: objectID), pid > 0, pid != selfPID else {
                continue
            }

            // Track all valid audio process objects so we get notified when any of them starts/stops output
            trackedObjectIDs.insert(objectID)

            let isRunningOutput = getProcessIsRunningOutput(objectID: objectID)
            guard isRunningOutput else {
                continue
            }

            let runningApp = NSRunningApplication(processIdentifier: pid)
            let rawBundleID = runningApp?.bundleIdentifier ?? getProcessBundleID(objectID: objectID)
            let resolvedAppInfo = resolveDisplayInfo(runningApp: runningApp, bundleID: rawBundleID, pid: pid)

            activePIDs.insert(pid)

            discovered.append(
                AudioAppProcess(
                    id: pid,
                    processObjectID: objectID,
                    pid: pid,
                    bundleIdentifier: rawBundleID,
                    name: resolvedAppInfo.name.isEmpty ? "Process \(pid)" : resolvedAppInfo.name,
                    icon: resolvedAppInfo.icon,
                    isRunningOutput: isRunningOutput
                )
            )
        }

        // Remove taps for processes that stopped outputting audio or disappeared from Core Audio
        let previousPIDs = Set(apps.map(\.pid))
        for gonePID in previousPIDs.subtracting(activePIDs) {
            onProcessTerminated?(gonePID)
        }

        syncProcessOutputListeners(activeObjectIDs: trackedObjectIDs)

        // Sort: actively playing first, then alphabetically
        discovered.sort { lhs, rhs in
            if lhs.isRunningOutput != rhs.isRunningOutput {
                return lhs.isRunningOutput && !rhs.isRunningOutput
            }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.pid < rhs.pid
        }

        apps = discovered
        onProcessesUpdated?(discovered)
    }

    private func syncProcessOutputListeners(activeObjectIDs: Set<AudioObjectID>) {
        // Remove stale listeners
        for (objectID, block) in processOutputListeners where !activeObjectIDs.contains(objectID) {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(objectID, &address, listenerQueue, block)
            processOutputListeners.removeValue(forKey: objectID)
        }

        // Add listeners for newly discovered process objects
        for objectID in activeObjectIDs where processOutputListeners[objectID] == nil {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.refreshProcessList()
                }
            }
            if AudioObjectAddPropertyListenerBlock(objectID, &address, listenerQueue, block) == noErr {
                processOutputListeners[objectID] = block
            }
        }
    }

    private func fetchProcessObjectList() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr,
              size > 0 else {
            return []
        }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objectIDs = [AudioObjectID](repeating: kAudioObjectUnknown, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &objectIDs) == noErr else {
            return []
        }
        return objectIDs
    }

    func translatePIDToProcessObject(_ pid: pid_t) -> AudioObjectID? {
        var pidValue = pid
        var processObjectID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &pidValue,
            &size,
            &processObjectID
        )
        guard status == noErr, processObjectID != kAudioObjectUnknown else { return nil }
        return processObjectID
    }

    private func getProcessPID(objectID: AudioObjectID) -> pid_t? {
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &pid)
        return status == noErr ? pid : nil
    }

    private func getProcessIsRunningOutput(objectID: AudioObjectID) -> Bool {
        var isRunning: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &isRunning)
        return status == noErr && isRunning != 0
    }

    private func getProcessBundleID(objectID: AudioObjectID) -> String? {
        var bundleID: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &bundleID) { ptr in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfBundleID = bundleID else { return nil }
        return cfBundleID as String
    }

    private func resolveDisplayInfo(
        runningApp: NSRunningApplication?,
        bundleID: String?,
        pid: pid_t
    ) -> (name: String, icon: NSImage?) {
        if let runningApp {
            let name = runningApp.localizedName ?? bundleID ?? "App \(pid)"
            return (name, runningApp.icon)
        }

        if let bundleID {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let name = FileManager.default.displayName(atPath: appURL.path)
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                return (name, icon)
            }
            let shortName = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            return (shortName, nil)
        }

        return ("", nil)
    }
}
