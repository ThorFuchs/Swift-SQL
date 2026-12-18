#define _GNU_SOURCE
#include "AllocationWindow.h"
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

typedef uint64_t (*read_counter)(unsigned int);
typedef int (*read_overflow)(void);
static read_counter count, nonnull, requested;
static read_overflow overflow;
static uint64_t before_calls[5], before_nonnull[5], before_requested[5];
static int active;

int swift_sql_window_begin(void) {
    if (active) return 0;
    count = (read_counter)dlsym(RTLD_DEFAULT, "swift_sql_count");
    nonnull = (read_counter)dlsym(RTLD_DEFAULT, "swift_sql_nonnull");
    requested = (read_counter)dlsym(RTLD_DEFAULT, "swift_sql_requested");
    overflow = (read_overflow)dlsym(RTLD_DEFAULT, "swift_sql_overflow");
    if (!count || !nonnull || !requested || !overflow || overflow()) return 0;
    for (unsigned int i = 0; i < 5; ++i) {
        before_calls[i] = count(i);
        before_nonnull[i] = nonnull(i);
        before_requested[i] = requested(i);
    }
    active = 1;
    return 1;
}

int swift_sql_window_end(void) {
    if (!active || overflow()) return 0;
    uint64_t calls[5], successes[5], bytes[5];
    for (unsigned int i = 0; i < 5; ++i) {
        uint64_t c = count(i), n = nonnull(i), b = requested(i);
        if (c < before_calls[i] || n < before_nonnull[i] || b < before_requested[i]) return 0;
        calls[i] = c - before_calls[i];
        successes[i] = n - before_nonnull[i];
        bytes[i] = b - before_requested[i];
    }
    active = 0;
    char out[800];
    int length = snprintf(out, sizeof(out),
        "SWIFT_SQL_WINDOW malloc=%" PRIu64 " calloc=%" PRIu64 " realloc=%" PRIu64 " free=%" PRIu64 " posix_memalign=%" PRIu64
        " malloc_nonnull=%" PRIu64 " malloc_requested=%" PRIu64 " calloc_nonnull=%" PRIu64 " calloc_requested=%" PRIu64
        " realloc_nonnull=%" PRIu64 " realloc_requested=%" PRIu64 " posix_nonnull=%" PRIu64 " posix_requested=%" PRIu64 "\n",
        calls[0], calls[1], calls[2], calls[3], calls[4], successes[0], bytes[0], successes[1], bytes[1],
        successes[2], bytes[2], successes[4], bytes[4]);
    if (length <= 0 || (size_t)length >= sizeof(out)) return 0;
    return write(STDERR_FILENO, out, (size_t)length) == length;
}
