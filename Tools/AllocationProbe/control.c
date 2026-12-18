#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
int main(void) {
 void (*reset)(void) = (void (*)(void))dlsym(RTLD_DEFAULT,"swift_sql_counts_reset");
 uint64_t (*count)(unsigned int) = (uint64_t (*)(unsigned int))dlsym(RTLD_DEFAULT,"swift_sql_count");
 if (!reset || !count) return 2;
 reset();
 void *p=malloc(7); void *q=calloc(4,4); p=realloc(p,48);
 void *aligned = NULL; errno = EDOM;
 if (posix_memalign(&aligned,64,33) != 0 || !aligned || (uintptr_t)aligned % 64 != 0 || errno != EDOM) return 3;
 free(p); free(q); free(aligned);
 uint64_t m=count(0), c=count(1), r=count(2), f=count(3), a=count(4);
 if (m!=1 || c!=1 || r!=1 || f!=3 || a!=1) { fprintf(stderr,"unexpected %lu %lu %lu %lu %lu\n",(unsigned long)m,(unsigned long)c,(unsigned long)r,(unsigned long)f,(unsigned long)a); return 1; }
 int sentinel = 0; void *unchanged = &sentinel; errno = EDOM;
 if (posix_memalign(&unchanged,3,33) != EINVAL || unchanged != &sentinel || errno != EDOM || count(4) != 2) return 4;
 puts("PASS exact malloc/calloc/realloc/free/posix_memalign calls and alignment semantics"); return 0;
}
