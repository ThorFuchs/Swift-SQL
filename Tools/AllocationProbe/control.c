#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
int main(void) {
 void (*reset)(void) = (void (*)(void))dlsym(RTLD_DEFAULT,"swift_sql_counts_reset");
 uint64_t (*count)(unsigned int) = (uint64_t (*)(unsigned int))dlsym(RTLD_DEFAULT,"swift_sql_count");
 if (!reset || !count) return 2;
 reset();
 void *p=malloc(7); void *q=calloc(4,4); p=realloc(p,48); free(p); free(q);
 uint64_t m=count(0), c=count(1), r=count(2), f=count(3);
 if (m!=1 || c!=1 || r!=1 || f!=2) { fprintf(stderr,"unexpected %lu %lu %lu %lu\n",(unsigned long)m,(unsigned long)c,(unsigned long)r,(unsigned long)f); return 1; }
 puts("PASS exact malloc/calloc/realloc/free calls"); return 0;
}
