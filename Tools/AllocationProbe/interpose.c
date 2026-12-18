#define _GNU_SOURCE
#include <stdatomic.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <unistd.h>

extern void *__libc_malloc(size_t);
extern void *__libc_calloc(size_t,size_t);
extern void *__libc_realloc(void *,size_t);
extern void __libc_free(void *);
static _Atomic uint64_t counts[4];
void *malloc(size_t n) { atomic_fetch_add_explicit(&counts[0],1,memory_order_relaxed); return __libc_malloc(n); }
void *calloc(size_t n, size_t s) { atomic_fetch_add_explicit(&counts[1],1,memory_order_relaxed); return __libc_calloc(n,s); }
void *realloc(void *p,size_t n) { atomic_fetch_add_explicit(&counts[2],1,memory_order_relaxed); return __libc_realloc(p,n); }
void free(void *p) { atomic_fetch_add_explicit(&counts[3],1,memory_order_relaxed); __libc_free(p); }
void swift_sql_counts_reset(void) { for (int i=0;i<4;i++) atomic_store_explicit(&counts[i],0,memory_order_relaxed); }
uint64_t swift_sql_count(unsigned int i) { return i<4 ? atomic_load_explicit(&counts[i],memory_order_relaxed) : 0; }
__attribute__((destructor)) static void report(void) {
 char out[250];
 int n=snprintf(out,sizeof(out),"SWIFT_SQL_MEMCOUNTS malloc=%lu calloc=%lu realloc=%lu free=%lu\n",(unsigned long)swift_sql_count(0),(unsigned long)swift_sql_count(1),(unsigned long)swift_sql_count(2),(unsigned long)swift_sql_count(3));
 if (n>0 && (size_t)n<sizeof(out)) (void)write(2,out,(size_t)n);
}
