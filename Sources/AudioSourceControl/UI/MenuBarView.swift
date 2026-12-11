import AppKit
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var audioMonitor: AudioMonitor
    @ObservedObject var tapController: ProcessTapController
    @ObservedObject var volumeStore: VolumeStore

    var body: some View {
        VStack(spacing: 0) {
            headerView

            Divider()

            if let errorMessage = tapController.lastError {
                errorBanner(errorMessage)
                Divider()
            }

            if audioMonitor.apps.isEmpty {
                emptyStateView
            } else {
                appListView
            }

            Divider()

            footerView
        }
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Subviews

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Audio Source Control")
                    .font(.headline)

                Spacer()

                Toggle(isOn: $volumeStore.allowBoost) {
                    Text("Boost 150%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            HStack(spacing: 6) {
                Image(systemName: "hifispeaker.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(audioMonitor.defaultOutputDevice?.name ?? "Sin dispositivo de salida")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func errorBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)

                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Button {
                    tapController.lastError = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button("Abrir Ajustes de Privacidad") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            .font(.caption2)
            .buttonStyle(.link)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.1))
    }

    private var emptyStateView: some View {
        VStack(spacing: 8) {
            Image(systemName: "speaker.wave.2.circle")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)

            Text("No hay aplicaciones de audio activas")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("Abre una app que reproduzca audio (Safari, Spotify, Zoom…) para verla aquí.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
    }

    @ViewBuilder
    private var appListView: some View {
        if audioMonitor.apps.count <= 6 {
            appRowsStack
                .padding(.vertical, 8)
        } else {
            ScrollView {
                appRowsStack
                    .padding(.vertical, 8)
            }
            .frame(height: 440)
        }
    }

    private var appRowsStack: some View {
        VStack(spacing: 4) {
            ForEach(audioMonitor.apps) { app in
                let pref = volumeStore.preference(for: app.bundleIdentifier)
                AppAudioRow(
                    app: app,
                    preference: pref,
                    outputDevices: audioMonitor.outputDevices,
                    defaultOutputDeviceName: audioMonitor.defaultOutputDevice?.name,
                    maxVolume: volumeStore.allowBoost ? 1.5 : 1.0,
                    isTapped: tapController.activeTappedPIDs.contains(app.pid),
                    onVolumeChange: { newVolume in
                        volumeStore.setVolume(newVolume, for: app.bundleIdentifier)
                        let current = volumeStore.preference(for: app.bundleIdentifier)
                        applySettings(for: app, preference: current, volumeOverride: newVolume)
                    },
                    onToggleMute: {
                        let current = volumeStore.preference(for: app.bundleIdentifier)
                        let nextMuted = !current.isMuted
                        volumeStore.setMuted(nextMuted, for: app.bundleIdentifier)
                        applySettings(for: app, preference: current, mutedOverride: nextMuted)
                    },
                    onOutputDeviceChange: { selectedUID in
                        volumeStore.setOutputDeviceUID(selectedUID, for: app.bundleIdentifier)
                        let current = volumeStore.preference(for: app.bundleIdentifier)
                        applySettings(for: app, preference: current, outputUIDOverride: .some(selectedUID))
                    }
                )
            }
        }
    }

    private func applySettings(
        for app: AudioAppProcess,
        preference: AppAudioPreference,
        volumeOverride: Float? = nil,
        mutedOverride: Bool? = nil,
        outputUIDOverride: String?? = nil
    ) {
        let preferredUID = outputUIDOverride ?? preference.outputDeviceUID
        let resolvedUID = audioMonitor.resolveOutputDeviceUID(preferredUID: preferredUID)
        let hasConnectedCustomDevice = preferredUID != nil &&
            audioMonitor.outputDevices.contains(where: { $0.uid == preferredUID })
        let usesDefaultOutput = !hasConnectedCustomDevice

        tapController.applyAudioSettings(
            for: app,
            targetOutputDeviceUID: resolvedUID,
            usesDefaultOutput: usesDefaultOutput,
            volume: volumeOverride ?? preference.volume,
            isMuted: mutedOverride ?? preference.isMuted
        )
    }

    private var footerView: some View {
        HStack {
            Button {
                audioMonitor.refreshAll()
            } label: {
                Label("Actualizar", systemImage: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Salir", systemImage: "power")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct AppAudioRow: View {
    let app: AudioAppProcess
    let preference: AppAudioPreference
    let outputDevices: [OutputDeviceInfo]
    let defaultOutputDeviceName: String?
    let maxVolume: Float
    let isTapped: Bool
    let onVolumeChange: (Float) -> Void
    let onToggleMute: () -> Void
    let onOutputDeviceChange: (String?) -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                appIcon
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if app.isRunningOutput {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 7, height: 7)
                                .help("Reproduciendo audio")
                        }
                    }
                }

                Spacer()

                Text("\(Int(round(effectiveDisplayValue * 100)))%")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(preference.isMuted ? .tertiary : .secondary)
                    .frame(width: 44, alignment: .trailing)

                Button(action: onToggleMute) {
                    Image(systemName: preference.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(preference.isMuted ? .red : .primary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(preference.isMuted ? Color.red.opacity(0.15) : Color.secondary.opacity(0.14))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(preference.isMuted ? "Activar sonido" : "Silenciar")
            }

            Slider(
                value: Binding(
                    get: { Double(effectiveDisplayValue) },
                    set: { newValue in
                        onVolumeChange(Float(newValue))
                    }
                ),
                in: 0.0...Double(maxVolume)
            )
            .controlSize(.regular)
            .disabled(preference.isMuted)
            .opacity(preference.isMuted ? 0.45 : 1.0)

            if !outputDevices.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .hidden()
                        .overlay {
                            Image(systemName: preference.outputDeviceUID == nil ? "hifispeaker" : "arrow.triangle.branch")
                                .font(.caption2)
                                .foregroundStyle(preference.outputDeviceUID == nil ? Color.secondary : Color.accentColor)
                        }

                    Text("Salida:")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker(
                        "",
                        selection: Binding(
                            get: {
                                if let uid = preference.outputDeviceUID,
                                   outputDevices.contains(where: { $0.uid == uid }) {
                                    return uid
                                }
                                return ""
                            },
                            set: { newValue in
                                onOutputDeviceChange(newValue.isEmpty ? nil : newValue)
                            }
                        )
                    ) {
                        Text(defaultLabel)
                            .tag("")

                        Divider()

                        ForEach(outputDevices) { device in
                            Text(device.name)
                                .tag(device.uid)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isTapped ? Color.accentColor.opacity(0.06) : Color.clear)
                .padding(.horizontal, 8)
        )
        .onChange(of: maxVolume) { _, newMax in
            if preference.volume > newMax {
                onVolumeChange(newMax)
            }
        }
    }

    private var effectiveDisplayValue: Float {
        min(preference.volume, maxVolume)
    }

    private var defaultLabel: String {
        if let defaultOutputDeviceName, !defaultOutputDeviceName.isEmpty {
            return "Predeterminado (\(defaultOutputDeviceName))"
        }
        return "Predeterminado del sistema"
    }

    @ViewBuilder
    private var appIcon: some View {
        if let nsImage = app.icon {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "app.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.secondary)
        }
    }
}
