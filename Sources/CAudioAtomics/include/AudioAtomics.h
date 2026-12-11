#ifndef AUDIO_ATOMICS_H
#define AUDIO_ATOMICS_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    _Atomic float gain;
    _Atomic bool muted;
} AudioGainState;

void audio_gain_state_init(AudioGainState *state, float initial_gain, bool initial_muted);
void audio_gain_state_set_gain(AudioGainState *state, float gain);
float audio_gain_state_get_gain(const AudioGainState *state);
void audio_gain_state_set_muted(AudioGainState *state, bool muted);
bool audio_gain_state_get_muted(const AudioGainState *state);

#ifdef __cplusplus
}
#endif

#endif /* AUDIO_ATOMICS_H */
