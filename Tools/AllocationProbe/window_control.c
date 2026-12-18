#define _POSIX_C_SOURCE 200112L
#include "AllocationWindow.h"
#include <stdlib.h>

int main(void) {
    /* These calls are intentionally outside the window. */
    void *before = malloc(100);
    if (!before) return 1;
    free(before);
    if (!swift_sql_window_begin()) return 2;
    if (swift_sql_window_begin()) return 8;
    void *p = malloc(7);
    void *q = calloc(4, 4);
    if (!p || !q) return 3;
    void *resized = realloc(p, 48);
    if (!resized) return 4;
    p = resized;
    void *aligned = NULL;
    if (posix_memalign(&aligned, 64, 33)) return 5;
    free(p); free(q); free(aligned);
    if (!swift_sql_window_end()) return 6;
    if (swift_sql_window_end()) return 9;
    void *after = malloc(200);
    if (!after) return 7;
    free(after);
    return 0;
}
