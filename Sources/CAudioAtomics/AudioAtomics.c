#include "AudioAtomics.h"
#include <stdatomic.h>

void audio_gain_state_init(AudioGainState *state, float initial_gain, bool initial_muted) {
    atomic_init(&state->gain, initial_gain);
    atomic_init(&state->muted, initial_muted);
}

void audio_gain_state_set_gain(AudioGainState *state, float gain) {
    atomic_store_explicit(&state->gain, gain, memory_order_relaxed);
}

float audio_gain_state_get_gain(const AudioGainState *state) {
    return atomic_load_explicit(&state->gain, memory_order_relaxed);
}

void audio_gain_state_set_muted(AudioGainState *state, bool muted) {
    atomic_store_explicit(&state->muted, muted, memory_order_relaxed);
}

bool audio_gain_state_get_muted(const AudioGainState *state) {
    return atomic_load_explicit(&state->muted, memory_order_relaxed);
}
