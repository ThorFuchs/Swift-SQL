#define _POSIX_C_SOURCE 200112L
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
    void *result = NULL;
    errno = EDOM;
    int valid = posix_memalign(&result, 64, 33);
    if (valid || !result || (uintptr_t)result % 64 || errno != EDOM) return 1;
    free(result);
    int marker = 0;
    void *unchanged = &marker;
    errno = EDOM;
    int invalid = posix_memalign(&unchanged, 3, 33);
    if (invalid != EINVAL || unchanged != &marker || errno != EDOM) return 2;
    void *zero = NULL;
    errno = EDOM;
    if (posix_memalign(&zero, 64, 0) || errno != EDOM) return 3;
    free(zero);
    volatile size_t huge = SIZE_MAX;
    unchanged = &marker;
    errno = EDOM;
    int failure = posix_memalign(&unchanged, 64, huge);
    int failure_errno = errno;
    if (failure != ENOMEM || unchanged != &marker) return 4;
    printf("PASS valid alignment, invalid alignment, errno, zero size and allocation failure errno=%d\n", failure_errno);
    return 0;
}
