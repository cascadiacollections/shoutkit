#ifndef RATTLE_ICY_BRIDGE_H
#define RATTLE_ICY_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Parse an `icy-metaint` header value. Returns 0 when the value is not
/// 1 to 15 ASCII digits around optional spaces or tabs.
size_t icy_metadata_step(const uint8_t *value, size_t value_len);

/// Demux `input` at `step`. Writes audio bytes to `audio_out` and returns the
/// audio length. `audio_cap` must be at least `input_len`. Metadata blocks are
/// not returned through this minimal bridge.
size_t icy_demux_audio(
    size_t step,
    const uint8_t *input,
    size_t input_len,
    uint8_t *audio_out,
    size_t audio_cap
);

#ifdef __cplusplus
}
#endif

#endif
