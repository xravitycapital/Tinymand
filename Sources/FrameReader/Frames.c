#include "FrameReader.h"
#include <zstd.h>

size_t tm_decode_frames(const uint8_t *bytes, size_t count, uint8_t *out, size_t capacity) {
    if (!bytes || !out || !count || !capacity) return 0;
    ZSTD_DStream *stream = ZSTD_createDStream();
    if (!stream) return 0;
    ZSTD_inBuffer input = {bytes, count, 0};
    ZSTD_outBuffer output = {out, capacity, 0};
    size_t status = ZSTD_DCtx_setParameter(stream, ZSTD_d_windowLogMax, 25);
    while (!ZSTD_isError(status) && input.pos < count && output.pos < capacity) {
        size_t before = input.pos, written = output.pos;
        status = ZSTD_decompressStream(stream, &output, &input);
        if (before == input.pos && written == output.pos) break;
    }
    ZSTD_freeDStream(stream);
    return status == 0 && input.pos == count ? output.pos : 0;
}
