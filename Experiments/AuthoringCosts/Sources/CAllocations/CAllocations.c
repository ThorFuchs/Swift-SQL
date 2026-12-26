#include "CAllocations.h"
#include <stddef.h>

static uint64_t requests;
static uint64_t bytes;

static inline void count(size_t size) {
    requests += 1;
    bytes += size;
}

#if defined(__APPLE__)
#include <malloc/malloc.h>

// libmalloc calls this hook for every request. The low bits of `type` tell what happened.
typedef void (*logger)(uint32_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uint32_t);
extern logger malloc_logger;

static void record(uint32_t type, uintptr_t zone, uintptr_t a, uintptr_t b, uintptr_t result, uint32_t skip) {
    (void)zone; (void)result; (void)skip;
    if ((type & 2) == 0) return;          // not an allocation
    count((type & 4) != 0 ? b : a);       // realloc passes the old pointer first
}

void allocations_start(void) { malloc_logger = record; }

static uint64_t in_use(void) {
    malloc_statistics_t statistics;
    malloc_zone_statistics(NULL, &statistics);
    return statistics.size_in_use;
}
#elif defined(__GLIBC__)
#include <errno.h>
#include <malloc.h>

// Defined in the executable, these replace the C library's functions for the Swift runtime too.
extern void *__libc_malloc(size_t);
extern void *__libc_calloc(size_t, size_t);
extern void *__libc_realloc(void *, size_t);
extern void *__libc_memalign(size_t, size_t);
extern void __libc_free(void *);

// mallinfo2 counts freed blocks in the thread cache as used, so the blocks are added up here.
static uint64_t held;

static void *handed_out(void *pointer, size_t size) {
    count(size);
    held += malloc_usable_size(pointer);
    return pointer;
}

void *malloc(size_t size) { return handed_out(__libc_malloc(size), size); }
void *calloc(size_t items, size_t size) { return handed_out(__libc_calloc(items, size), items * size); }
void *aligned_alloc(size_t alignment, size_t size) { return handed_out(__libc_memalign(alignment, size), size); }
void *realloc(void *pointer, size_t size) {
    held -= malloc_usable_size(pointer);
    return handed_out(__libc_realloc(pointer, size), size);
}
int posix_memalign(void **result, size_t alignment, size_t size) {
    void *pointer = handed_out(__libc_memalign(alignment, size), size);
    if (pointer == NULL) return ENOMEM;
    *result = pointer;
    return 0;
}
void free(void *pointer) {
    held -= malloc_usable_size(pointer);
    __libc_free(pointer);
}

void allocations_start(void) {}

static uint64_t in_use(void) { return held; }
#else
#error "Only macOS and Linux with glibc are supported"
#endif

AllocationCounts allocations_now(void) {
    AllocationCounts counts = { requests, bytes, in_use() };
    return counts;
}
