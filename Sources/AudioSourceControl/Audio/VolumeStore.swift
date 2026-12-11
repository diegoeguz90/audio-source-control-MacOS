import Foundation

struct AppAudioPreference: Codable, Equatable {
    var volume: Float
    var isMuted: Bool
    var outputDeviceUID: String?

    static let `default` = AppAudioPreference(volume: 1.0, isMuted: false, outputDeviceUID: nil)
}

@MainActor
final class VolumeStore: ObservableObject {
    private let defaults: UserDefaults
    private let preferencesKey = "com.audiosourcecontrol.appPreferences.v1"
    private let allowBoostKey = "com.audiosourcecontrol.allowBoost"

    @Published private(set) var preferences: [String: AppAudioPreference] = [:]
    @Published var allowBoost: Bool {
        didSet {
            defaults.set(allowBoost, forKey: allowBoostKey)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.allowBoost = defaults.bool(forKey: allowBoostKey)
        loadPreferences()
    }

    func preference(for bundleIdentifier: String?) -> AppAudioPreference {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else {
            return .default
        }
        return preferences[bundleIdentifier] ?? .default
    }

    func setVolume(_ volume: Float, for bundleIdentifier: String?) {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return }
        var pref = preferences[bundleIdentifier] ?? .default
        pref.volume = volume
        preferences[bundleIdentifier] = pref
        savePreferences()
    }

    func setMuted(_ isMuted: Bool, for bundleIdentifier: String?) {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return }
        var pref = preferences[bundleIdentifier] ?? .default
        pref.isMuted = isMuted
        preferences[bundleIdentifier] = pref
        savePreferences()
    }

    func setOutputDeviceUID(_ uid: String?, for bundleIdentifier: String?) {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return }
        var pref = preferences[bundleIdentifier] ?? .default
        pref.outputDeviceUID = uid
        preferences[bundleIdentifier] = pref
        savePreferences()
    }

    private func loadPreferences() {
        guard let data = defaults.data(forKey: preferencesKey),
              let decoded = try? JSONDecoder().decode([String: AppAudioPreference].self, from: data) else {
            return
        }
        preferences = decoded
    }

    private func savePreferences() {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: preferencesKey)
    }
}
