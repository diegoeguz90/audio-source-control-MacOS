import CAudioAtomics
import CoreAudio
import Foundation

private func processTapIOProc(
    _ inDevice: AudioObjectID,
    _ inNow: UnsafePointer<AudioTimeStamp>,
    _ inInputData: UnsafePointer<AudioBufferList>,
    _ inInputTime: UnsafePointer<AudioTimeStamp>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>,
    _ inOutputTime: UnsafePointer<AudioTimeStamp>,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let inClientData else { return noErr }
    let statePtr = inClientData.assumingMemoryBound(to: AudioGainState.self)

    let isMuted = audio_gain_state_get_muted(statePtr)
    let gain = audio_gain_state_get_gain(statePtr)

    let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
    let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

    if isMuted || gain <= 0.0001 {
        for index in 0..<outBuffers.count {
            if let outData = outBuffers[index].mData {
                memset(outData, 0, Int(outBuffers[index].mDataByteSize))
            }
        }
        return noErr
    }

    @inline(__always)
    func applyGain(_ sample: Float32, gain: Float32, softClip: Bool) -> Float32 {
        let scaled = sample * gain
        if softClip && abs(scaled) > 0.85 {
            return tanhf(scaled)
        }
        return scaled
    }

    let applySoftClip = gain > 1.0

    // Case 1: Interleaved stereo input -> Non-interleaved multi-buffer output (e.g., Bluetooth / USB)
    if inBuffers.count == 1,
       inBuffers[0].mNumberChannels == 2,
       outBuffers.count >= 2,
       outBuffers[0].mNumberChannels == 1,
       outBuffers[1].mNumberChannels == 1,
       let inData = inBuffers[0].mData,
       let outLeftData = outBuffers[0].mData,
       let outRightData = outBuffers[1].mData {
        let inFrames = Int(inBuffers[0].mDataByteSize) / (MemoryLayout<Float32>.size * 2)
        let outFrames = min(
            Int(outBuffers[0].mDataByteSize) / MemoryLayout<Float32>.size,
            Int(outBuffers[1].mDataByteSize) / MemoryLayout<Float32>.size
        )
        let frameCount = min(inFrames, outFrames)
        let src = inData.assumingMemoryBound(to: Float32.self)
        let dstL = outLeftData.assumingMemoryBound(to: Float32.self)
        let dstR = outRightData.assumingMemoryBound(to: Float32.self)

        for frame in 0..<frameCount {
            dstL[frame] = applyGain(src[frame * 2], gain: gain, softClip: applySoftClip)
            dstR[frame] = applyGain(src[frame * 2 + 1], gain: gain, softClip: applySoftClip)
        }
        for index in 2..<outBuffers.count {
            if let extraData = outBuffers[index].mData {
                memset(extraData, 0, Int(outBuffers[index].mDataByteSize))
            }
        }
        return noErr
    }

    // Case 2: Non-interleaved stereo input -> Interleaved stereo output
    if inBuffers.count >= 2,
       inBuffers[0].mNumberChannels == 1,
       inBuffers[1].mNumberChannels == 1,
       outBuffers.count == 1,
       outBuffers[0].mNumberChannels == 2,
       let inLeftData = inBuffers[0].mData,
       let inRightData = inBuffers[1].mData,
       let outData = outBuffers[0].mData {
        let inFrames = min(
            Int(inBuffers[0].mDataByteSize) / MemoryLayout<Float32>.size,
            Int(inBuffers[1].mDataByteSize) / MemoryLayout<Float32>.size
        )
        let outFrames = Int(outBuffers[0].mDataByteSize) / (MemoryLayout<Float32>.size * 2)
        let frameCount = min(inFrames, outFrames)
        let srcL = inLeftData.assumingMemoryBound(to: Float32.self)
        let srcR = inRightData.assumingMemoryBound(to: Float32.self)
        let dst = outData.assumingMemoryBound(to: Float32.self)

        for frame in 0..<frameCount {
            dst[frame * 2] = applyGain(srcL[frame], gain: gain, softClip: applySoftClip)
            dst[frame * 2 + 1] = applyGain(srcR[frame], gain: gain, softClip: applySoftClip)
        }
        return noErr
    }

    // Case 3: Mono output (e.g., Bluetooth HFP / mono speaker) from interleaved stereo tap
    if inBuffers.count == 1,
       inBuffers[0].mNumberChannels == 2,
       outBuffers.count == 1,
       outBuffers[0].mNumberChannels == 1,
       let inData = inBuffers[0].mData,
       let outData = outBuffers[0].mData {
        let inFrames = Int(inBuffers[0].mDataByteSize) / (MemoryLayout<Float32>.size * 2)
        let outFrames = Int(outBuffers[0].mDataByteSize) / MemoryLayout<Float32>.size
        let frameCount = min(inFrames, outFrames)
        let src = inData.assumingMemoryBound(to: Float32.self)
        let dst = outData.assumingMemoryBound(to: Float32.self)

        for frame in 0..<frameCount {
            let mono = (src[frame * 2] + src[frame * 2 + 1]) * 0.5
            dst[frame] = applyGain(mono, gain: gain, softClip: applySoftClip)
        }
        return noErr
    }

    // Case 4: Matching buffer layout
    let pairCount = min(inBuffers.count, outBuffers.count)

    for index in 0..<pairCount {
        guard let inData = inBuffers[index].mData,
              let outData = outBuffers[index].mData else {
            continue
        }

        let inByteSize = Int(inBuffers[index].mDataByteSize)
        let outByteSize = Int(outBuffers[index].mDataByteSize)
        let byteCount = min(inByteSize, outByteSize)
        let sampleCount = byteCount / MemoryLayout<Float32>.size

        let src = inData.assumingMemoryBound(to: Float32.self)
        let dst = outData.assumingMemoryBound(to: Float32.self)

        if gain == 1.0 {
            memcpy(dst, src, byteCount)
        } else {
            for i in 0..<sampleCount {
                dst[i] = applyGain(src[i], gain: gain, softClip: applySoftClip)
            }
        }

        if outByteSize > byteCount {
            memset(outData.advanced(by: byteCount), 0, outByteSize - byteCount)
        }
    }

    if outBuffers.count > pairCount {
        for index in pairCount..<outBuffers.count {
            if let outData = outBuffers[index].mData {
                memset(outData, 0, Int(outBuffers[index].mDataByteSize))
            }
        }
    }

    return noErr
}

@MainActor
final class ProcessTapController: ObservableObject {
    private struct TapSession {
        let pid: pid_t
        let processObjectID: AudioObjectID
        let bundleIdentifier: String?
        let outputDeviceUID: String
        var usesDefaultOutput: Bool
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
        let gainStatePtr: UnsafeMutablePointer<AudioGainState>
        var volume: Float
        var isMuted: Bool
    }

    @Published private(set) var activeTappedPIDs: Set<pid_t> = []
    @Published var lastError: String?

    private var sessions: [pid_t: TapSession] = [:]

    static func linearGain(forSliderValue sliderValue: Float) -> Float {
        let clamped = max(0.0, min(1.5, sliderValue))
        if clamped <= 1.0 {
            return clamped * clamped
        }
        return clamped
    }

    func applyAudioSettings(
        for process: AudioAppProcess,
        targetOutputDeviceUID: String?,
        usesDefaultOutput: Bool,
        volume: Float,
        isMuted: Bool
    ) {
        guard let targetOutputDeviceUID, !targetOutputDeviceUID.isEmpty else {
            lastError = "No se encontró un dispositivo de salida disponible."
            return
        }

        let needsTap = isMuted || abs(volume - 1.0) > 0.005 || !usesDefaultOutput

        if let existing = sessions[process.pid] {
            if !needsTap {
                destroySession(existing)
                sessions.removeValue(forKey: process.pid)
                activeTappedPIDs = Set(sessions.keys)
                return
            }

            if existing.outputDeviceUID != targetOutputDeviceUID {
                destroySession(existing)
                sessions.removeValue(forKey: process.pid)
                activeTappedPIDs = Set(sessions.keys)

                createTap(
                    for: process,
                    outputDeviceUID: targetOutputDeviceUID,
                    usesDefaultOutput: usesDefaultOutput,
                    volume: volume,
                    isMuted: isMuted
                )
                return
            }

            let linearGain = Self.linearGain(forSliderValue: volume)
            audio_gain_state_set_gain(existing.gainStatePtr, linearGain)
            audio_gain_state_set_muted(existing.gainStatePtr, isMuted)

            var updated = existing
            updated.volume = volume
            updated.isMuted = isMuted
            updated.usesDefaultOutput = usesDefaultOutput
            sessions[process.pid] = updated
            return
        }

        // Only create a tap when the user modifies volume away from 100%, mutes, or selects a custom output device
        guard needsTap else { return }

        createTap(
            for: process,
            outputDeviceUID: targetOutputDeviceUID,
            usesDefaultOutput: usesDefaultOutput,
            volume: volume,
            isMuted: isMuted
        )
    }

    func syncPersistedPreferences(
        for processes: [AudioAppProcess],
        audioMonitor: AudioMonitor,
        volumeStore: VolumeStore
    ) {
        for process in processes {
            let pref = volumeStore.preference(for: process.bundleIdentifier)
            guard let targetUID = audioMonitor.resolveOutputDeviceUID(preferredUID: pref.outputDeviceUID) else {
                continue
            }
            let hasConnectedCustomDevice = pref.outputDeviceUID != nil &&
                audioMonitor.outputDevices.contains(where: { $0.uid == pref.outputDeviceUID })
            let usesDefaultOutput = !hasConnectedCustomDevice

            let needsTap = pref.isMuted || abs(pref.volume - 1.0) > 0.005 || !usesDefaultOutput
            if needsTap && sessions[process.pid] == nil {
                createTap(
                    for: process,
                    outputDeviceUID: targetUID,
                    usesDefaultOutput: usesDefaultOutput,
                    volume: pref.volume,
                    isMuted: pref.isMuted
                )
            }
        }
    }

    func removeTap(for pid: pid_t) {
        guard let session = sessions.removeValue(forKey: pid) else { return }
        destroySession(session)
        activeTappedPIDs = Set(sessions.keys)
    }

    func handleDefaultOutputDeviceChanged(
        to newOutputDevice: OutputDeviceInfo,
        processes: [AudioAppProcess]
    ) {
        let defaultFollowingSessions = sessions.values.filter { $0.usesDefaultOutput }
        guard !defaultFollowingSessions.isEmpty else { return }

        let processByPID = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) })

        for session in defaultFollowingSessions {
            sessions.removeValue(forKey: session.pid)
            destroySession(session)

            guard let process = processByPID[session.pid] else { continue }
            createTap(
                for: process,
                outputDeviceUID: newOutputDevice.uid,
                usesDefaultOutput: true,
                volume: session.volume,
                isMuted: session.isMuted
            )
        }
        activeTappedPIDs = Set(sessions.keys)
    }

    func handleOutputDevicesChanged(
        audioMonitor: AudioMonitor,
        volumeStore: VolumeStore
    ) {
        let availableUIDs = Set(audioMonitor.outputDevices.map(\.uid))
        let orphanedSessions = sessions.values.filter { !availableUIDs.contains($0.outputDeviceUID) }
        guard !orphanedSessions.isEmpty else { return }

        let defaultUID = audioMonitor.defaultOutputDevice?.uid
        let fallbackUID: String? = if let defaultUID, availableUIDs.contains(defaultUID) {
            defaultUID
        } else {
            audioMonitor.outputDevices.first?.uid
        }
        guard let fallbackUID else { return }

        let processByPID = Dictionary(uniqueKeysWithValues: audioMonitor.apps.map { ($0.pid, $0) })
        for session in orphanedSessions {
            sessions.removeValue(forKey: session.pid)
            destroySession(session)

            guard let process = processByPID[session.pid] else { continue }
            let pref = volumeStore.preference(for: process.bundleIdentifier)
            let candidateUID = audioMonitor.resolveOutputDeviceUID(preferredUID: pref.outputDeviceUID)
            let resolvedUID = candidateUID.flatMap { availableUIDs.contains($0) ? $0 : nil } ?? fallbackUID
            createTap(
                for: process,
                outputDeviceUID: resolvedUID,
                usesDefaultOutput: pref.outputDeviceUID == nil,
                volume: session.volume,
                isMuted: session.isMuted
            )
        }
        activeTappedPIDs = Set(sessions.keys)
    }

    func teardownAll() {
        let allSessions = Array(sessions.values)
        sessions.removeAll()
        activeTappedPIDs.removeAll()

        for session in allSessions {
            destroySession(session)
        }
    }

    // MARK: - Private Tap Creation & Teardown

    private func createTap(
        for process: AudioAppProcess,
        outputDeviceUID: String,
        usesDefaultOutput: Bool,
        volume: Float,
        isMuted: Bool
    ) {
        let tapDescription = CATapDescription(stereoMixdownOfProcesses: [process.processObjectID])
        tapDescription.name = "AudioSourceControl-\(process.pid)"
        tapDescription.muteBehavior = .mutedWhenTapped
        tapDescription.isPrivate = true

        var tapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &tapID)
        guard tapStatus == noErr, tapID != kAudioObjectUnknown else {
            lastError = formatCoreAudioError(
                "No se pudo crear el Process Tap para \(process.name)",
                status: tapStatus
            )
            return
        }

        guard let tapUID = getTapUID(tapID: tapID) else {
            AudioHardwareDestroyProcessTap(tapID)
            lastError = "No se pudo obtener el UID del Process Tap para \(process.name)."
            return
        }

        let aggregateUID = "com.audiosourcecontrol.agg.\(process.pid).\(UUID().uuidString)"
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AudioSourceControl-\(process.pid)",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceClockDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputDeviceUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: tapUID
                ]
            ]
        ]

        var aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregateDeviceID)
        guard aggStatus == noErr, aggregateDeviceID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(tapID)
            lastError = formatCoreAudioError(
                "No se pudo crear el Aggregate Device para \(process.name)",
                status: aggStatus
            )
            return
        }

        let gainStatePtr = UnsafeMutablePointer<AudioGainState>.allocate(capacity: 1)
        let initialGain = Self.linearGain(forSliderValue: volume)
        audio_gain_state_init(gainStatePtr, initialGain, isMuted)

        var ioProcID: AudioDeviceIOProcID?
        let ioProcStatus = AudioDeviceCreateIOProcID(
            aggregateDeviceID,
            processTapIOProc,
            UnsafeMutableRawPointer(gainStatePtr),
            &ioProcID
        )
        guard ioProcStatus == noErr, let createdIOProcID = ioProcID else {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            AudioHardwareDestroyProcessTap(tapID)
            gainStatePtr.deallocate()
            lastError = formatCoreAudioError(
                "No se pudo registrar el IOProc para \(process.name)",
                status: ioProcStatus
            )
            return
        }

        let startStatus = AudioDeviceStart(aggregateDeviceID, createdIOProcID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(aggregateDeviceID, createdIOProcID)
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            AudioHardwareDestroyProcessTap(tapID)
            gainStatePtr.deallocate()
            lastError = formatCoreAudioError(
                "No se pudo iniciar el audio del Aggregate Device para \(process.name)",
                status: startStatus
            )
            return
        }

        lastError = nil
        let session = TapSession(
            pid: process.pid,
            processObjectID: process.processObjectID,
            bundleIdentifier: process.bundleIdentifier,
            outputDeviceUID: outputDeviceUID,
            usesDefaultOutput: usesDefaultOutput,
            tapID: tapID,
            aggregateDeviceID: aggregateDeviceID,
            ioProcID: createdIOProcID,
            gainStatePtr: gainStatePtr,
            volume: volume,
            isMuted: isMuted
        )
        sessions[process.pid] = session
        activeTappedPIDs = Set(sessions.keys)
    }

    private func destroySession(_ session: TapSession) {
        AudioDeviceStop(session.aggregateDeviceID, session.ioProcID)
        AudioDeviceDestroyIOProcID(session.aggregateDeviceID, session.ioProcID)
        AudioHardwareDestroyAggregateDevice(session.aggregateDeviceID)
        AudioHardwareDestroyProcessTap(session.tapID)
        session.gainStatePtr.deallocate()
    }

    private func getTapUID(tapID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &uid) { ptr in
            AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfUID = uid else { return nil }
        return cfUID as String
    }

    private func formatCoreAudioError(_ message: String, status: OSStatus) -> String {
        "\(message) (OSStatus: \(status)). Verifica el permiso en Ajustes del Sistema > Privacidad y seguridad > Grabación de pantalla y audio del sistema."
    }
}
