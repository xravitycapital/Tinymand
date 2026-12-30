#include <stddef.h>
#include <stdint.h>

// Returns zero for invalid streams or when the requested size is exceeded.
size_t tm_decode_frames(const uint8_t *bytes, size_t count, uint8_t *out, size_t capacity);
