#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
int main(void) {
 void (*reset)(void)=(void (*)(void))dlsym(RTLD_DEFAULT,"swift_sql_counts_reset");
 uint64_t (*count)(unsigned int)=(uint64_t (*)(unsigned int))dlsym(RTLD_DEFAULT,"swift_sql_count");
 uint64_t (*nonnull)(unsigned int)=(uint64_t (*)(unsigned int))dlsym(RTLD_DEFAULT,"swift_sql_nonnull");
 uint64_t (*requested)(unsigned int)=(uint64_t (*)(unsigned int))dlsym(RTLD_DEFAULT,"swift_sql_requested");
 int (*overflow)(void)=(int (*)(void))dlsym(RTLD_DEFAULT,"swift_sql_overflow");
 if (!reset || !count || !nonnull || !requested || !overflow) return 2;
 reset();
 void *p=malloc(7); void *q=calloc(4,4);
 if (!p || !q) return 3;
 void *resized=realloc(p,48); if (!resized) { free(p); free(q); return 3; } p=resized;
 void *aligned=NULL; errno=EDOM;
 if (posix_memalign(&aligned,64,33)!=0 || !aligned || (uintptr_t)aligned%64!=0 || errno!=EDOM) return 3;
 free(p); free(q); free(aligned);
 if (count(0)!=1 || count(1)!=1 || count(2)!=1 || count(3)!=3 || count(4)!=1 || overflow()) return 4;
 if (nonnull(0)!=1 || nonnull(1)!=1 || nonnull(2)!=1 || nonnull(4)!=1) return 5;
 if (requested(0)!=7 || requested(1)!=16 || requested(2)!=48 || requested(4)!=33) return 6;
 int sentinel=0; void *unchanged=&sentinel; errno=EDOM;
 if (posix_memalign(&unchanged,3,33)!=EINVAL || unchanged!=&sentinel || errno!=EDOM || count(4)!=2) return 7;
 volatile size_t huge=SIZE_MAX;
 if (malloc(huge)!=NULL || calloc(huge,2)!=NULL) return 8;
 if (nonnull(0)!=1 || nonnull(1)!=1 || requested(0)!=7 || requested(1)!=16 || overflow()) return 9;
 unsigned char *retained=malloc(7); if (!retained) return 10; retained[0]=0x5a;
 if (realloc(retained,huge)!=NULL || retained[0]!=0x5a || nonnull(2)!=1 || requested(2)!=48) return 11;
 free(retained);
 puts("PASS exact calls, non-null returns, requested bytes, failed requests and alignment semantics");
 return 0;
}
