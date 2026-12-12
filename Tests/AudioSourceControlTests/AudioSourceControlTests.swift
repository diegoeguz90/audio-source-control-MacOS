import Foundation
import Testing
import CAudioAtomics
@testable import AudioSourceControl

@Suite("AudioSourceControl Tests")
struct AudioSourceControlTests {
    @Test("CAudioAtomics initializes, updates, and reads gain and mute state")
    func audioGainStateAtomics() {
        var state = AudioGainState()
        audio_gain_state_init(&state, 0.75, false)

        #expect(abs(audio_gain_state_get_gain(&state) - 0.75) < 0.0001)
        #expect(!audio_gain_state_get_muted(&state))

        audio_gain_state_set_gain(&state, 1.25)
        audio_gain_state_set_muted(&state, true)

        #expect(abs(audio_gain_state_get_gain(&state) - 1.25) < 0.0001)
        #expect(audio_gain_state_get_muted(&state))
    }

    @Test("VolumeStore persists per-app audio preferences")
    @MainActor
    func volumeStorePersistsPreferences() {
        let suiteName = "com.audiosourcecontrol.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = VolumeStore(defaults: defaults)
        #expect(store.preference(for: "com.apple.Music") == .default)

        store.setVolume(0.45, for: "com.apple.Music")
        store.setMuted(true, for: "com.apple.Music")
        store.setOutputDeviceUID("BuiltInSpeaker", for: "com.apple.Music")

        let reloaded = VolumeStore(defaults: defaults)
        let pref = reloaded.preference(for: "com.apple.Music")
        #expect(abs(pref.volume - 0.45) < 0.0001)
        #expect(pref.isMuted)
        #expect(pref.outputDeviceUID == "BuiltInSpeaker")
    }
}
