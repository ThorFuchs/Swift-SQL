#pragma once
#include <stdint.h>

// Counts heap requests of the whole process, for single-threaded measurements.
typedef struct {
    uint64_t requests;  // malloc, calloc, realloc and aligned variants
    uint64_t bytes;     // sum of the requested sizes
    uint64_t inUse;     // bytes the allocator currently has handed out; always 0 on macOS
} AllocationCounts;

void allocations_start(void);
AllocationCounts allocations_now(void);
